defmodule HamsterTravel.Mcp do
  @moduledoc "Authenticated, bounded travel planning operations shared by MCP transports."

  use Boundary, deps: [HamsterTravel.{Accounts, Geo, Places, Planning, Repo, Utilities}]

  alias HamsterTravel.Accounts
  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Geo

  alias HamsterTravel.Mcp.{
    Catalog,
    Guidance,
    Journals,
    Locations,
    Markdown,
    MarkdownEdits,
    OAuth,
    Photos,
    Receipt,
    Records,
    Scheduling,
    Schema
  }

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.Trip
  alias HamsterTravel.Repo

  @spec tools() :: [map()]
  defdelegate tools(), to: Catalog

  @spec instructions() :: String.t()
  defdelegate instructions(), to: Guidance

  @spec oauth_resource() :: String.t()
  defdelegate oauth_resource(), to: OAuth, as: :resource

  @spec oauth_scopes() :: [String.t()]
  defdelegate oauth_scopes(), to: OAuth, as: :scopes

  @spec oauth_client(String.t()) :: map() | nil
  defdelegate oauth_client(id), to: OAuth, as: :client

  @spec oauth_validate_authorization(map()) :: :ok | {:error, String.t()}
  defdelegate oauth_validate_authorization(params),
    to: OAuth,
    as: :validate_authorization

  @spec oauth_authorize(User.t(), map()) :: {:ok, String.t()} | {:error, String.t()}
  defdelegate oauth_authorize(user, params), to: OAuth, as: :authorize

  @spec oauth_exchange(map()) :: {:ok, map()} | {:error, String.t()}
  defdelegate oauth_exchange(params), to: OAuth, as: :exchange

  @spec oauth_authenticate(String.t()) :: {:ok, User.t(), [String.t()]} | :error
  defdelegate oauth_authenticate(token), to: OAuth, as: :authenticate

  @spec oauth_revoke(String.t(), String.t()) :: :ok
  defdelegate oauth_revoke(token, client_id), to: OAuth, as: :revoke

  @spec call(User.t(), [String.t()], String.t(), map()) :: {:ok, map()} | {:error, map()}
  def call(user, scopes, name, args) do
    with %{} = tool <- Enum.find(Catalog.tools(), &(&1["name"] == name)),
         :ok <- authorize_tool(tool, scopes),
         :ok <- Schema.validate(args, tool["inputSchema"]) do
      execute(Accounts.preload_user(user), name, args)
    else
      nil -> {:error, %{code: "unknown_tool", message: "Unknown tool"}}
      error -> error
    end
  end

  defp authorize_tool(tool, scopes) do
    [scheme] = tool["securitySchemes"]

    if Enum.all?(scheme["scopes"], &(&1 in scopes)),
      do: :ok,
      else:
        {:error,
         %{code: "insufficient_scope", message: "Reconnect with the required travel scope"}}
  end

  defp execute(_user, "get_journal_skill", _args), do: {:ok, %{skill: Guidance.journal_skill()}}
  defp execute(user, "get_journal", args), do: Journals.read(user, args)

  defp execute(user, "search_trips", args) do
    limit = args["limit"] || 20
    offset = args["offset"] || 0

    trips =
      Planning.search_trips(user,
        query: args["query"],
        status: args["status"],
        offset: offset,
        limit: limit + 1
      )

    {:ok,
     %{
       trips: trips |> Enum.take(limit) |> Enum.map(&Records.summary/1),
       next_offset: if(length(trips) > limit, do: offset + limit)
     }}
  end

  defp execute(user, "get_trip", args) do
    case fetch_trip(user, args["trip_id"]) do
      nil -> {:error, %{code: "not_found", message: "Trip not found"}}
      trip -> {:ok, read_trip(trip, user, args)}
    end
  end

  defp execute(_user, "search_cities", args) do
    results =
      Enum.map(args["queries"], fn query ->
        query = query |> String.split(",", parts: 2) |> hd() |> String.trim()

        cities =
          Enum.map(if(query == "", do: [], else: Geo.search_cities(query)), fn city ->
            %{
              id: city.id,
              name: city.name,
              name_ru: city.name_ru,
              country: city.country_code,
              region: city.region_name,
              lat: city.lat,
              lon: city.lon
            }
          end)

        %{query: query, cities: cities}
      end)

    {:ok, %{results: results}}
  end

  defp execute(user, "search_places", args), do: Locations.search(user, args)

  defp execute(user, name, args) do
    Photos.with_uploads(fn ->
      Planning.without_broadcasts(fn ->
        Repo.transaction(fn -> write(user, name, args) end)
      end)
    end)
    |> case do
      {:ok, {:written, result, trip}} ->
        if name in ~w(save_journal upload_journal_illustration),
          do: Planning.notify_journal_updated(trip),
          else: Planning.notify_trip_updated(trip)

        {:ok, result}

      {:ok, {:replayed, result}} ->
        {:ok, result}

      {:error, {:preview, result}} ->
        {:ok, Map.put(result, :dry_run, true)}

      {:error, _reason} = error ->
        error
    end
  end

  defp fetch_trip(user, id, lock \\ false), do: Planning.get_visible_trip(user, id, lock: lock)

  defp read_trip(trip, user, args) do
    offset = args["offset"] || 0
    limit = args["limit"] || 100

    sections =
      args["sections"] || ~w(destinations accommodations transfers activities bookmarked_places)

    selected = Enum.map(sections, &String.to_existing_atom/1)

    data =
      Map.new(selected, fn section ->
        records =
          trip
          |> Map.fetch!(section)
          |> Records.ordered(section)
          |> Enum.filter(&in_days?(&1, args["days"], trip))

        entries =
          records
          |> Enum.drop(offset)
          |> Enum.take(limit)
          |> Enum.map(&read_record(&1, section, trip, args))

        {section,
         %{
           items: entries,
           total: length(records),
           next_offset: if(length(records) > offset + limit, do: offset + limit)
         }}
      end)

    Map.merge(data, %{
      trip: Records.summary(trip),
      revision: Records.revision(trip),
      editable: Planning.authorized?(:edit, trip, user)
    })
  end

  defp read_record(photo, :photos, trip, _args), do: Photos.for_mcp(photo, trip)

  defp read_record(record, section, _trip, args),
    do: Records.for_mcp(record, section, args["detail"] || "summary")

  defp in_days?(_record, nil, _trip), do: true
  defp in_days?(%Planning.Photo{} = photo, days, trip), do: Photos.in_days?(photo, days, trip)
  defp in_days?(%{day_index: day}, days, _trip), do: day in days

  defp in_days?(%{start_day: first, end_day: last}, days, _trip),
    do: Enum.any?(days, &(&1 in first..last))

  defp in_days?(_record, _days, _trip), do: true

  defp write(user, name, args) do
    # Serializes retries by this user, including whole-trip creates with no trip ID yet.
    Accounts.lock_user!(user)

    fingerprint_args =
      case name do
        "upload_trip_photos" ->
          Photos.fingerprint_args(args)

        "upload_journal_illustration" when is_map_key(args, "files") ->
          Map.update!(args, "files", fn files ->
            Enum.map(files, &Map.delete(&1, "download_url"))
          end)

        _ ->
          args
      end

    fingerprint =
      :crypto.hash(:sha256, :erlang.term_to_binary({name, fingerprint_args}, [:deterministic]))

    receipt = Repo.get_by(Receipt, user_id: user.id, request_id: args["request_id"])

    case receipt do
      %Receipt{fingerprint: ^fingerprint, result: result} ->
        if name in ~w(save_journal upload_journal_illustration),
          do: Journals.authorize!(user, args)

        {:replayed, result}

      %Receipt{} ->
        fail("idempotency_conflict", "request_id was already used with different arguments")

      nil ->
        perform_write(user, name, args, fingerprint)
    end
  end

  defp perform_write(user, name, args, fingerprint) do
    if args["request_id"] == "", do: fail("invalid_arguments", "request_id must not be empty")

    {trip, result} =
      if name in ~w(save_journal upload_journal_illustration) do
        Journals.write(user, name, args)
      else
        write_trip(user, name, args)
      end

    receipt(user, args, fingerprint, result, trip)
  end

  defp write_trip(user, name, args) do
    trip = prepare_trip(user, name, args)

    changes = write_changes(trip, user, name, args)

    trip = Planning.get_trip!(trip.id)
    trip = maybe_move_day(trip, user, args["move_day"])
    if name != "upload_trip_photos", do: validate_all_days(trip)

    result =
      %{
        trip_id: trip.id,
        url: HamsterTravel.Utilities.public_url() <> "/trips/" <> trip.slug,
        revision: Records.revision(trip)
      }
      |> Map.merge(changes)

    {trip, result}
  end

  defp receipt(user, args, fingerprint, result, trip) do
    if args["dry_run"], do: Repo.rollback({:preview, result})

    Repo.insert!(%Receipt{
      user_id: user.id,
      request_id: args["request_id"],
      fingerprint: fingerprint,
      result: result |> Jason.encode!() |> Jason.decode!()
    })

    {:written, result, trip}
  end

  defp write_changes(trip, user, "upload_trip_photos", args),
    do: %{photos: Photos.upload(trip, user, args)}

  defp write_changes(trip, user, name, args) do
    results =
      args
      |> Map.get("items", [])
      |> Enum.with_index()
      |> Enum.map(fn {item, index} -> change_item(trip, user, name, item, index) end)

    %{results: results}
  end

  defp prepare_trip(user, "create_trip", args) do
    defaults = %{
      "status" => Trip.draft(),
      "private" => false,
      "currency" => "EUR",
      "people_count" => 2,
      "dates_unknown" => true,
      "duration" => 1
    }

    attrs = Map.merge(defaults, trip_attrs(args["trip"]))

    Planning.create_trip(attrs, user) |> unwrap()
  end

  defp prepare_trip(user, _name, args) do
    trip = fetch_trip(user, args["trip_id"], true) || fail("not_found", "Trip not found")

    unless Planning.authorized?(:edit, trip, user),
      do: fail("forbidden", "Trip is read-only for this account")

    unless Records.revision(trip) == args["expected_revision"],
      do: fail("revision_conflict", "Trip changed; read it again before applying edits")

    case args["trip"] do
      nil -> trip
      attrs -> update_metadata(trip, attrs, args["recalculate_budget"])
    end
  end

  defp update_metadata(trip, attrs, recalculate_budget) do
    updated = Planning.update_trip(trip, trip_attrs(attrs)) |> unwrap()
    refreshed = Planning.get_trip!(trip.id)

    if trip.status != Trip.finished() and updated.status == Trip.finished() and
         recalculate_budget != true and estimates(trip) != estimates(refreshed),
       do:
         fail(
           "budget_recalculation_required",
           "Finishing overwrites category estimates with actual totals; use recalculate_budget=true only when requested"
         )

    for section <- [:destinations, :accommodations], original <- Map.fetch!(trip, section) do
      saved = Enum.find(Map.fetch!(refreshed, section), &(&1.id == original.id))

      if {original.start_day, original.end_day} != {saved.start_day, saved.end_day},
        do:
          fail(
            "invalid_arguments",
            "Shortening would clip existing ranges; explicitly adjust stays and destinations first"
          )
    end

    updated
  end

  defp estimates(trip) do
    trip.budget_categories
    |> Enum.map(&{&1.id, &1.recalculated, &1.estimated_expense.price})
    |> Enum.sort()
  end

  defp trip_attrs(attrs) do
    if attrs["currency"], do: money(%{"amount" => "0", "currency" => attrs["currency"]}, "EUR")
    attrs = infer_schedule(attrs)
    if attrs["status"], do: Map.update!(attrs, "status", &status/1), else: attrs
  end

  defp infer_schedule(attrs) do
    case Enum.map(~w(start_date end_date duration), &Map.has_key?(attrs, &1)) do
      [true, true, false] ->
        Map.put(attrs, "dates_unknown", false)

      [false, false, true] ->
        Map.put(attrs, "dates_unknown", true)

      [false, false, false] ->
        attrs

      _ ->
        fail("invalid_arguments", "Supply start_date and end_date together, or supply duration")
    end
  end

  defp status("draft"), do: Trip.draft()
  defp status("planned"), do: Trip.planned()
  defp status("finished"), do: Trip.finished()

  defp change_item(trip, user, name, item, index) do
    {section, create, update, delete} = Records.entities(user)[item["type"]]
    existing = find_item(trip, section, item["id"])

    result =
      if name == "delete_trip_items" do
        if Map.get(existing, :expense) != nil and item["delete_cost"] != true,
          do:
            fail(
              "linked_cost_confirmation_required",
              "Deleting this item also deletes its expense; use delete_cost=true only when requested"
            )

        delete.(existing)
      else
        attrs = item_attrs(trip, item, existing, index)
        if existing, do: update.(existing, attrs), else: create.(trip, attrs)
      end

    record = unwrap(result, index)
    %{index: index, type: item["type"], id: record.id, ref: item["ref"]}
  end

  defp find_item(_trip, _section, nil), do: nil

  defp find_item(trip, section, id) do
    # Refresh the collection so later operations can reference changes from this batch.
    trip = Planning.get_trip!(trip.id)

    record =
      Enum.find(Map.fetch!(trip, section), &(&1.id == id)) ||
        fail("not_found", "Item not found in trip")

    if section == :expenses and not standalone?(record),
      do: fail("invalid_arguments", "Edit linked expenses using the parent item's cost")

    record
  end

  defp standalone?(expense) do
    Enum.all?(
      ~w(activity_id accommodation_id transfer_id day_expense_id budget_category_id)a,
      &is_nil(Map.get(expense, &1))
    )
  end

  defp item_attrs(trip, item, existing, index) do
    attrs =
      item["data"]
      |> protect_text(existing)
      |> sanitize(item["type"])
      |> edit_text(item, existing)
      |> add_expense(item["type"], trip, existing)

    attrs =
      if item["type"] == "activity" and is_nil(existing),
        do: Map.put_new(attrs, "priority", 2),
        else: attrs

    attrs =
      if item["type"] in ~w(activity day_expense) and Map.has_key?(attrs, "day_index") and
           (is_nil(existing) or attrs["day_index"] != existing.day_index),
         do: Map.put_new(attrs, "position", :last),
         else: attrs

    validate_city_ids(attrs)

    with {:ok, attrs} <- Scheduling.item_attrs(item["type"], attrs, existing),
         {:ok, attrs} <- Locations.item_attrs(item["type"], attrs, existing) do
      attrs
    else
      {:error, error} -> Repo.rollback(Map.put(error, :index, index))
    end
  end

  defp protect_text(attrs, nil), do: attrs

  defp protect_text(attrs, existing) do
    for key <- ~w(text description note), Map.has_key?(attrs, key) do
      old = Map.get(existing, String.to_existing_atom(key))

      if old not in [nil, ""] and attrs[key] not in prose_versions(old, existing),
        do:
          fail(
            "text_edit_required",
            "Use text_edits to append or replace an exact excerpt of existing prose"
          )
    end

    # Echoing an unchanged body must not normalize or strip existing HTML attributes.
    Map.reject(attrs, fn {key, value} ->
      key in ~w(text description note) and
        value in prose_versions(Map.get(existing, String.to_existing_atom(key)), existing)
    end)
  end

  defp prose_versions(value, %Planning.BookmarkedPlace{}), do: [value]
  defp prose_versions(value, _record), do: [value, Markdown.to_markdown(value)]

  defp edit_text(attrs, item, existing) do
    Enum.reduce(item["text_edits"] || [], attrs, fn edit, result ->
      field = edit["field"]
      validate_text_target(item, existing, field)

      old = Map.get(result, field, Map.get(existing, String.to_existing_atom(field)) || "")

      edited =
        case apply_text_edit(item["type"], old, edit) do
          {:ok, edited} -> edited
          {:error, code, message} -> fail(code, message)
        end

      if prose_length(edited, item["type"]) > max(8_000, prose_length(old, item["type"])),
        do:
          fail(
            "invalid_arguments",
            "Edited text exceeds 8000 characters or grows an existing longer body"
          )

      Map.put(result, field, edited)
    end)
  end

  defp apply_text_edit("bookmarked_place", text, edit),
    do: HamsterTravel.Mcp.PlainTextEdits.apply(text, edit["find"], edit["replace"])

  defp apply_text_edit(_type, text, edit),
    do: MarkdownEdits.apply(text, edit["find"], edit["replace"])

  defp prose_length(text, "bookmarked_place"), do: String.length(text)
  defp prose_length(text, _type), do: text |> Markdown.to_markdown() |> String.length()

  defp validate_text_target(item, existing, field) do
    unless existing && Map.has_key?(Catalog.data_fields(item["type"]), field) &&
             field in ~w(text description note) && not Map.has_key?(item["data"], field),
           do:
             fail(
               "invalid_arguments",
               "text_edits requires an existing prose field omitted from data"
             )
  end

  defp sanitize(attrs, type) do
    Enum.reduce(attrs, %{}, fn {key, value}, result ->
      value =
        if key in ~w(text description note) && type != "bookmarked_place",
          do: Markdown.to_html(value),
          else: value

      if key == "link" and value != "" and URI.parse(value).scheme not in ["https", "http"],
        do: fail("invalid_arguments", "Links must use HTTP or HTTPS")

      Map.put(result, key, value)
    end)
  end

  defp add_expense(attrs, type, trip, existing) do
    case Map.pop(attrs, "cost") do
      {nil, attrs} ->
        attrs

      {cost, attrs} ->
        expense = %{
          "price" => money(cost, existing_currency(existing, trip.currency)),
          "trip_id" => trip.id
        }

        expense =
          case existing do
            %{expense: %{id: id}} -> Map.put(expense, "id", id)
            _ -> expense
          end

        if type == "expense",
          do: Map.merge(attrs, expense),
          else: Map.put(attrs, "expense", expense)
    end
  end

  defp existing_currency(%{price: %Money{currency: currency}}, _default), do: currency
  defp existing_currency(%{expense: %{price: %Money{currency: currency}}}, _default), do: currency
  defp existing_currency(_existing, default), do: default

  defp money(cost, currency) do
    unless Regex.match?(~r/^\d{1,12}(\.\d{1,4})?$/, cost["amount"]),
      do:
        fail(
          "invalid_arguments",
          "Cost must be a non-negative decimal with up to 12 integer and 4 fractional digits"
        )

    case Money.new(cost["currency"] || currency, cost["amount"]) do
      %Money{amount: amount} = price ->
        if Decimal.compare(amount, 0) == :lt,
          do: fail("invalid_arguments", "Cost cannot be negative")

        price

      _ ->
        fail("invalid_arguments", "Invalid monetary amount or currency")
    end
  end

  defp validate_city_ids(attrs) do
    Enum.each(~w(city_id departure_city_id arrival_city_id), fn key ->
      if attrs[key] && is_nil(Geo.get_city(attrs[key])),
        do: fail("invalid_arguments", "Unknown city ID")
    end)
  end

  defp maybe_move_day(trip, _user, nil), do: trip

  defp maybe_move_day(trip, user, %{"from" => from, "to" => to}),
    do: Planning.move_trip_day(trip, from, to, user) |> unwrap()

  defp validate_all_days(trip) do
    Enum.each(
      [:destinations, :accommodations, :transfers, :activities, :day_expenses],
      fn section ->
        Enum.each(Map.fetch!(trip, section), fn record ->
          days =
            if Map.has_key?(record, :day_index),
              do: [record.day_index],
              else: [record.start_day, record.end_day]

          unless Enum.all?(days, &(&1 in 0..(trip.duration - 1))),
            do: fail("invalid_arguments", "Item day must be within trip duration")
        end)
      end
    )
  end

  defp unwrap(result, index \\ nil)
  defp unwrap({:ok, record}, _index), do: record

  defp unwrap({:error, %Ecto.Changeset{} = changeset}, index) do
    errors =
      changeset
      |> Ecto.Changeset.traverse_errors(fn {message, _opts} -> message end)
      |> Map.new(fn
        {:dates_unknown, messages} -> {:start_date, messages}
        field -> field
      end)

    Repo.rollback(%{code: "validation_error", index: index, fields: errors})
  end

  defp unwrap({:error, reason}, _index), do: fail("validation_error", to_string(reason))
  defp fail(code, message), do: Repo.rollback(%{code: code, message: message})
end
