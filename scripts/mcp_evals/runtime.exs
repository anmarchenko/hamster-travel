defmodule HamsterTravelMcpEvalRuntime do
  import Ecto.Query
  alias HamsterTravel.{Accounts, Planning, Repo}
  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Mcp.{Credential, OAuth, Receipt, Records}
  alias HamsterTravel.Planning.{Trip, TripTombstone}

  def check! do
    unless Repo.config()[:database] == "hamster_travel_dev",
      do: raise("Evaluations require the development database")
  end

  def trip_ids, do: Repo.all(from t in Trip, select: t.id)

  def snapshot(ids) do
    check!()

    Map.new(ids, fn id ->
      trip = Planning.get_trip!(id)

      sections =
        Map.new(Records.entities(), fn {_type, {section, _, _, _}} ->
          {section,
           Enum.map(Map.fetch!(trip, section), &Records.serialize(&1, section))
           |> Enum.sort_by(& &1.id)}
        end)

      categories =
        Enum.map(trip.budget_categories, fn category ->
          setting =
            case category.food_setting do
              nil ->
                nil

              setting ->
                Map.take(setting, [:id, :days_count, :people_count, :calculation_mode])
                |> Map.put(:price_per_day, %{
                  amount: Decimal.to_string(setting.price_per_day.amount),
                  currency: to_string(setting.price_per_day.currency)
                })
            end

          category
          |> Map.take([:id, :name, :kind, :recalculated])
          |> Map.put(:food_setting, setting)
        end)
        |> Enum.sort_by(& &1.id)

      {id,
       sections
       |> Map.put(:trip, Records.summary(trip))
       |> Map.put(:budget_categories, categories)}
    end)
  end

  def prepare(run_id, cases) do
    check!()
    client_id = "local-eval-" <> run_id
    clients = Application.get_env(:hamster_travel, :mcp_clients, %{})

    Application.put_env(
      :hamster_travel,
      :mcp_clients,
      Map.put(clients, client_id, %{
        name: "Local MCP evaluations",
        redirect_uris: ["https://client.example/callback"]
      })
    )

    {:ok, result} =
      Repo.transaction(fn ->
        Enum.map(cases, fn spec ->
          source = Planning.get_trip!(spec["source_id"])

          {:ok, user} =
            Accounts.register_user(%{
              "name" => "Local MCP evaluation",
              "email" => "mcp-eval-#{run_id}-#{spec["case"]}@example.invalid",
              "password" => Base.url_encode64(:crypto.strong_rand_bytes(32)),
              "default_currency" => "EUR",
              "locale" => "en"
            })

          attrs =
            source
            |> Map.take([
              :name,
              :dates_unknown,
              :duration,
              :start_date,
              :end_date,
              :currency,
              :people_count
            ])
            |> Map.merge(%{
              private: true,
              status: Trip.planned(),
              name: source.name <> " [MCP eval #{run_id}-#{spec["case"]}]"
            })

          {:ok, trip} = Planning.create_trip(attrs, user, source)
          trip = Planning.get_trip!(trip.id)

          target_activity =
            Enum.find(trip.activities, &(&1.name == spec["activity_name"])) ||
              Enum.find(
                trip.activities |> Enum.sort_by(&{&1.day_index, &1.rank, &1.name}),
                &(&1.description not in [nil, ""] and &1.expense != nil)
              ) ||
              List.first(trip.activities)

          if spec["case"] == "foreign_cost" do
            {:ok, _} =
              Planning.update_expense(target_activity.expense, %{
                "price" => Money.new(:USD, "62.50")
              })
          end

          trip = Planning.get_trip!(trip.id)
          target_activity = Enum.find(trip.activities, &(&1.id == target_activity.id))

          note =
            Enum.find(trip.notes, &(&1.title == spec["note_title"])) ||
              Enum.find(
                Enum.sort_by(trip.notes, &{&1.rank, &1.title}),
                &(&1.text not in [nil, ""])
              )

          verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

          params = %{
            "client_id" => client_id,
            "redirect_uri" => "https://client.example/callback",
            "response_type" => "code",
            "resource" => OAuth.resource(),
            "scope" => "travel:read travel:write",
            "code_challenge_method" => "S256",
            "code_challenge" => Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)
          }

          {:ok, code} = OAuth.authorize(user, params)

          {:ok, tokens} =
            OAuth.exchange(
              Map.merge(params, %{
                "grant_type" => "authorization_code",
                "code" => code,
                "code_verifier" => verifier
              })
            )

          %{
            case: spec["case"],
            user_id: user.id,
            trip_id: trip.id,
            source_id: source.id,
            client_id: client_id,
            access_token: tokens.access_token,
            activity: Map.take(target_activity, [:id, :name, :day_index]),
            note: if(note, do: Map.take(note, [:id, :title])),
            duration: trip.duration,
            original: snapshot([trip.id])[trip.id]
          }
        end)
      end)

    result
  end

  def cleanup(client_ids, users, trips) do
    check!()

    existing_users = Repo.all(from u in User, where: u.id in ^users)
    existing_trips = Repo.all(from t in Trip, where: t.id in ^trips)

    unless Enum.all?(existing_users, fn user ->
             String.starts_with?(user.email, "mcp-eval-") and
               String.ends_with?(user.email, "@example.invalid")
           end) and
             Enum.all?(existing_trips, fn trip ->
               trip.author_id in users and String.contains?(trip.name, "[MCP eval ")
             end),
           do: raise("Cleanup refused: records are not disposable evaluation fixtures")

    Enum.each(trips, fn id ->
      case Repo.get(Trip, id) do
        nil -> :ok
        trip -> {:ok, _} = Planning.delete_trip(trip)
      end
    end)

    Enum.each(users, fn id ->
      Repo.delete_all(from t in TripTombstone, where: t.author_id == ^id)
      Repo.delete_all(from r in Receipt, where: r.user_id == ^id)
      Repo.delete_all(from c in Credential, where: c.user_id == ^id)
      Repo.delete_all(from u in User, where: u.id == ^id)
    end)

    Application.put_env(
      :hamster_travel,
      :mcp_clients,
      Map.drop(Application.get_env(:hamster_travel, :mcp_clients, %{}), client_ids)
    )

    %{deleted_trips: length(trips), deleted_users: length(users)}
  end
end
