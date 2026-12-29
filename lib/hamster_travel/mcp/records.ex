defmodule HamsterTravel.Mcp.Records do
  @moduledoc false
  alias HamsterTravel.Mcp.Markdown
  alias HamsterTravel.Mcp.Scheduling
  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.Location

  @spec entities(HamsterTravel.Accounts.User.t() | nil) :: map()
  def entities(user \\ nil) do
    %{
      "destination" =>
        {:destinations, &Planning.create_destination/2, &Planning.update_destination/2,
         &Planning.delete_destination/1},
      "accommodation" =>
        {:accommodations, &Planning.create_accommodation/2, &Planning.update_accommodation/2,
         &Planning.delete_accommodation/1},
      "transfer" =>
        {:transfers, &Planning.create_transfer/2, &Planning.update_transfer/2,
         &Planning.delete_transfer/1},
      "activity" =>
        {:activities, &Planning.create_activity/2, &Planning.update_activity/2,
         &Planning.delete_activity/1},
      "bookmarked_place" =>
        {:bookmarked_places,
         fn trip, attrs -> Planning.create_bookmarked_place(trip, user, attrs) end,
         fn record, attrs ->
           Planning.update_bookmarked_place(
             %Planning.Trip{id: record.trip_id},
             user,
             record.id,
             attrs
           )
         end,
         fn record ->
           Planning.delete_bookmarked_place(%Planning.Trip{id: record.trip_id}, user, record.id)
         end},
      "note" =>
        {:notes, &Planning.create_note/2, &Planning.update_note/2, &Planning.delete_note/1},
      "day_expense" =>
        {:day_expenses, &Planning.create_day_expense/2, &Planning.update_day_expense/2,
         &Planning.delete_day_expense/1},
      "expense" =>
        {:expenses, &Planning.create_expense/2, &Planning.update_expense/2,
         &Planning.delete_expense/1}
    }
  end

  @spec section_fields(atom()) :: [atom()]
  def section_fields(:destinations), do: ~w(id city_id start_day end_day)a

  def section_fields(:accommodations),
    do: ~w(id name link note start_day end_day)a

  def section_fields(:transfers),
    do:
      ~w(id transport_mode day_index departure_city_id arrival_city_id departure_time arrival_time note
      vessel_number carrier departure_station arrival_station)a

  def section_fields(:activities),
    do: ~w(id name day_index priority link description rank)a

  def section_fields(:bookmarked_places), do: ~w(id name description)a

  def section_fields(:notes), do: ~w(id title text rank)a
  def section_fields(:day_expenses), do: ~w(id name link day_index rank)a

  def section_fields(:expenses),
    do:
      ~w(id name budget_category_id budget_role activity_id accommodation_id transfer_id day_expense_id)a

  @spec summary_fields() :: [atom()]
  def summary_fields,
    do: ~w(id name slug status start_date end_date duration currency people_count)a

  @spec summary(struct()) :: map()
  def summary(trip) do
    trip
    |> Map.take(summary_fields())
    |> Map.update!(:status, &String.replace_prefix(&1, String.slice(&1, 0, 2), ""))
    |> compact()
  end

  @spec ordered([struct()], atom()) :: [struct()]
  def ordered(records, section) when section in [:activities, :day_expenses],
    do: Enum.sort_by(records, &{&1.day_index, &1.rank, &1.id})

  def ordered(records, :notes), do: Enum.sort_by(records, &{&1.rank, &1.id})

  def ordered(records, section) when section in [:destinations, :accommodations],
    do: Enum.sort_by(records, &{&1.start_day, &1.id})

  def ordered(records, :transfers),
    do: Enum.sort_by(records, &{&1.day_index, &1.departure_time, &1.id})

  def ordered(records, section) when section in [:expenses, :bookmarked_places],
    do: Enum.sort_by(records, & &1.id)

  def ordered(records, :photos), do: Enum.sort_by(records, &{&1.inserted_at, &1.id})

  @spec serialize(struct(), atom(), String.t()) :: map()
  def serialize(record, section, detail \\ "full") do
    fields = section_fields(section)
    fields = if detail == "summary", do: fields -- ~w(description text note)a, else: fields

    record
    |> Map.take(fields)
    |> add_location(record)
    |> add_transfer_locations(record)
    |> add_cost(record)
    |> add_city(record)
    |> compact()
  end

  @spec for_mcp(struct(), atom(), String.t()) :: map()
  def for_mcp(record, section, detail) do
    record
    |> serialize(section, detail)
    |> public_locations()
    |> Scheduling.for_mcp(record)
    |> Map.new(fn
      {key, value} when key in [:text, :description, :note] -> {key, prose(value, section)}
      pair -> pair
    end)
  end

  defp prose(value, :bookmarked_places), do: value
  defp prose(value, _section), do: Markdown.to_markdown(value)

  defp public_locations(record) do
    record = Map.drop(record, Location.fields() -- ~w(address lat lon)a)

    Enum.reduce([:departure_location, :arrival_location], record, fn field, record ->
      case Map.fetch(record, field) do
        {:ok, location} -> Map.put(record, field, Map.take(location, [:lat, :lon]))
        :error -> record
      end
    end)
  end

  @spec revision(Planning.Trip.t()) :: String.t()
  def revision(trip) do
    sections =
      Map.new(entities(), fn {_type, {section, _, _, _}} ->
        {section,
         trip |> Map.fetch!(section) |> Enum.map(&serialize(&1, section)) |> Enum.sort_by(& &1.id)}
      end)

    categories =
      trip.budget_categories
      |> Enum.map(fn category ->
        setting =
          case category.food_setting do
            nil ->
              nil

            setting ->
              Map.take(setting, ~w(days_count people_count price_per_day calculation_mode)a)
          end

        {category.id, category.name, category.kind, category.recalculated, setting}
      end)
      |> Enum.sort()

    metadata = Map.merge(summary(trip), Map.take(trip, [:private, :dates_unknown]))

    photos =
      trip.photos
      |> Enum.map(
        &Map.take(&1, ~w(id storage_key file activity_id transfer_id accommodation_id)a)
      )
      |> Enum.sort_by(& &1.id)

    {metadata, sections, categories, photos}
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp add_location(result, %{location: %Location{} = location}),
    do: Map.merge(result, Map.take(location, Location.fields()))

  defp add_location(result, _record), do: result

  defp add_transfer_locations(result, %Planning.Transfer{} = transfer) do
    Enum.reduce([:departure_location, :arrival_location], result, fn field, result ->
      case Map.fetch!(transfer, field) do
        %Location{} = location ->
          Map.put(result, field, Map.take(location, Location.fields() -- [:address]))

        nil ->
          result
      end
    end)
  end

  defp add_transfer_locations(result, _record), do: result

  defp add_cost(result, %{price: %Money{} = price}), do: Map.put(result, :cost, money(price))

  defp add_cost(result, %{expense: %{price: %Money{} = price}}),
    do: Map.put(result, :cost, money(price))

  defp add_cost(result, _record), do: result

  defp add_city(result, %{city: %{name: name, country_code: country}}),
    do: Map.merge(result, %{city: name, country: country})

  defp add_city(result, _record), do: result

  defp money(price),
    do: %{amount: Decimal.to_string(price.amount, :normal), currency: to_string(price.currency)}

  defp compact(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) or value == "" end)
end
