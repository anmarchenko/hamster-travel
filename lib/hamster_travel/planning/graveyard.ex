defmodule HamsterTravel.Planning.Graveyard do
  @moduledoc false

  alias HamsterTravel.Repo

  alias HamsterTravel.Planning.{
    Accommodation,
    Activity,
    ActivityMap,
    ActivityRoutePreference,
    BudgetCategories,
    BudgetCategory,
    BudgetCategoryFoodSetting,
    DayExpense,
    Destination,
    Expense,
    HotelRoutePreference,
    Journals,
    Location,
    Note,
    Photos,
    Transfer,
    Trip,
    TripTombstone
  }

  @payload_version 2

  def create_trip_tombstone!(%Trip{} = trip) do
    %TripTombstone{}
    |> TripTombstone.changeset(%{
      original_slug: to_string(trip.slug),
      author_id: trip.author_id,
      payload: build_trip_tombstone_payload(trip),
      payload_version: @payload_version
    })
    |> insert_or_rollback()
  end

  def restore_trip_from_tombstone(%TripTombstone{payload_version: @payload_version} = tombstone) do
    Repo.transaction(fn ->
      trip =
        tombstone
        |> build_trip_restore_attrs()
        |> then(&Trip.changeset(%Trip{}, &1))
        |> insert_or_rollback()

      tombstone.payload
      |> restore_trip_associations(trip)

      delete_or_rollback(tombstone)
      trip
    end)
    |> case do
      {:ok, %Trip{} = trip} -> {:ok, trip}
      {:error, reason} -> {:error, reason}
    end
  end

  def restore_trip_from_tombstone(%TripTombstone{}),
    do: {:error, :unsupported_payload_version}

  def restore_trip_from_tombstone(tombstone_id) when is_binary(tombstone_id) do
    tombstone_id
    |> get_trip_tombstone!()
    |> restore_trip_from_tombstone()
  end

  def get_trip_tombstone!(id) do
    Repo.get!(TripTombstone, id)
  end

  defp build_trip_tombstone_payload(%Trip{} = trip) do
    %{
      "version" => @payload_version,
      "trip" => trip_payload(trip),
      "destinations" => Enum.map(trip.destinations, &destination_payload/1),
      "accommodations" => Enum.map(trip.accommodations, &accommodation_payload/1),
      "transfers" => Enum.map(trip.transfers, &transfer_payload/1),
      "activities" => Enum.map(trip.activities, &activity_payload/1),
      "hotel_routes" =>
        Enum.map(ActivityMap.hotel_preferences(trip.id), fn {{hotel, activity, direction}, mode} ->
          %{"hotel" => hotel, "activity" => activity, "direction" => direction, "mode" => mode}
        end),
      "activity_routes" =>
        Enum.map(ActivityMap.preferences(trip.id), fn {{from, to}, mode} ->
          %{"from" => from, "to" => to, "mode" => mode}
        end),
      "day_expenses" => Enum.map(trip.day_expenses, &day_expense_payload/1),
      "notes" => Enum.map(trip.notes, &note_payload/1),
      "journal" => Journals.volume_snapshot(trip),
      "journal_entries" => Journals.snapshot(trip),
      "budget_categories" => Enum.map(trip.budget_categories, &budget_category_payload/1),
      "expenses" => standalone_expenses_payload(trip.expenses)
    }
  end

  defp trip_payload(%Trip{} = trip) do
    %{
      "name" => trip.name,
      "slug" => to_string(trip.slug),
      "status" => trip.status,
      "dates_unknown" => trip.dates_unknown,
      "start_date" => date_to_iso(trip.start_date),
      "end_date" => date_to_iso(trip.end_date),
      "duration" => trip.duration,
      "currency" => trip.currency,
      "people_count" => trip.people_count,
      "private" => trip.private,
      "author_id" => trip.author_id,
      "inserted_at" => datetime_to_iso(trip.inserted_at),
      "updated_at" => datetime_to_iso(trip.updated_at)
    }
  end

  defp destination_payload(%Destination{} = destination) do
    %{
      "city_id" => destination.city_id,
      "start_day" => destination.start_day,
      "end_day" => destination.end_day,
      "inserted_at" => datetime_to_iso(destination.inserted_at),
      "updated_at" => datetime_to_iso(destination.updated_at)
    }
  end

  defp accommodation_payload(%Accommodation{} = accommodation) do
    %{
      "original_id" => accommodation.id,
      "name" => accommodation.name,
      "link" => accommodation.link,
      "location" => location_payload(accommodation.location),
      "note" => accommodation.note,
      "start_day" => accommodation.start_day,
      "end_day" => accommodation.end_day,
      "photos" => Photos.snapshot(accommodation.id, :accommodation_id),
      "expense" => expense_payload(accommodation.expense),
      "inserted_at" => datetime_to_iso(accommodation.inserted_at),
      "updated_at" => datetime_to_iso(accommodation.updated_at)
    }
  end

  defp transfer_payload(%Transfer{} = transfer) do
    %{
      "day_index" => transfer.day_index,
      "transport_mode" => transfer.transport_mode,
      "departure_time" => datetime_to_iso(transfer.departure_time),
      "arrival_time" => datetime_to_iso(transfer.arrival_time),
      "note" => transfer.note,
      "vessel_number" => transfer.vessel_number,
      "carrier" => transfer.carrier,
      "departure_station" => transfer.departure_station,
      "departure_location" => location_payload(transfer.departure_location),
      "arrival_location" => location_payload(transfer.arrival_location),
      "arrival_station" => transfer.arrival_station,
      "departure_city_id" => transfer.departure_city_id,
      "arrival_city_id" => transfer.arrival_city_id,
      "photos" => Photos.snapshot(transfer.id, :transfer_id),
      "expense" => expense_payload(transfer.expense),
      "inserted_at" => datetime_to_iso(transfer.inserted_at),
      "updated_at" => datetime_to_iso(transfer.updated_at)
    }
  end

  defp activity_payload(%Activity{} = activity) do
    %{
      "original_id" => activity.id,
      "name" => activity.name,
      "day_index" => activity.day_index,
      "priority" => activity.priority,
      "link" => activity.link,
      "location" => location_payload(activity.location),
      "description" => activity.description,
      "rank" => activity.rank,
      "photos" => Photos.snapshot(activity.id, :activity_id),
      "expense" => expense_payload(activity.expense),
      "inserted_at" => datetime_to_iso(activity.inserted_at),
      "updated_at" => datetime_to_iso(activity.updated_at)
    }
  end

  defp location_payload(nil), do: nil

  defp location_payload(%Location{} = location) do
    location
    |> Map.take(Location.fields())
    |> Map.new(fn {key, value} -> {Atom.to_string(key), value} end)
  end

  defp restore_location(%{"location" => nil}), do: nil

  defp restore_location(%{"location" => attrs}) do
    %Location{}
    |> Ecto.Changeset.cast(attrs, Location.fields())
    |> Ecto.Changeset.apply_changes()
  end

  # Older tombstones saved only a free-text address.
  defp restore_location(payload) do
    case payload["address"] do
      address when is_binary(address) and address != "" -> %Location{address: address}
      _ -> nil
    end
  end

  defp day_expense_payload(%DayExpense{} = day_expense) do
    %{
      "name" => day_expense.name,
      "link" => day_expense.link,
      "day_index" => day_expense.day_index,
      "rank" => day_expense.rank,
      "expense" => expense_payload(day_expense.expense),
      "inserted_at" => datetime_to_iso(day_expense.inserted_at),
      "updated_at" => datetime_to_iso(day_expense.updated_at)
    }
  end

  defp note_payload(%Note{} = note) do
    %{
      "title" => note.title,
      "text" => note.text,
      "rank" => note.rank,
      "inserted_at" => datetime_to_iso(note.inserted_at),
      "updated_at" => datetime_to_iso(note.updated_at)
    }
  end

  defp budget_category_payload(%BudgetCategory{} = category) do
    %{
      "name" => category.name,
      "kind" => category.kind,
      "recalculated" => category.recalculated,
      "estimated_expense" => expense_payload(category.estimated_expense),
      "actual_expenses" => Enum.map(category.actual_expenses, &expense_payload/1),
      "food_setting" => food_setting_payload(category.food_setting),
      "inserted_at" => datetime_to_iso(category.inserted_at),
      "updated_at" => datetime_to_iso(category.updated_at)
    }
  end

  defp food_setting_payload(%BudgetCategoryFoodSetting{} = food_setting) do
    %{
      "price_per_day" => money_to_payload(food_setting.price_per_day),
      "days_count" => food_setting.days_count,
      "people_count" => food_setting.people_count,
      "calculation_mode" => food_setting.calculation_mode
    }
  end

  defp food_setting_payload(_), do: nil

  defp expense_payload(%Expense{} = expense) do
    %{
      "name" => expense.name,
      "price" => money_to_payload(expense.price),
      "inserted_at" => datetime_to_iso(expense.inserted_at),
      "updated_at" => datetime_to_iso(expense.updated_at)
    }
  end

  defp expense_payload(_), do: nil

  defp standalone_expenses_payload(expenses) do
    expenses
    |> Enum.filter(&standalone_expense?/1)
    |> Enum.map(&expense_payload/1)
  end

  defp standalone_expense?(%Expense{} = expense) do
    is_nil(expense.accommodation_id) and
      is_nil(expense.transfer_id) and
      is_nil(expense.activity_id) and
      is_nil(expense.day_expense_id) and
      is_nil(expense.budget_category_id)
  end

  defp build_trip_restore_attrs(%TripTombstone{} = tombstone) do
    trip_payload = Map.get(tombstone.payload, "trip", %{})
    dates_unknown = Map.get(trip_payload, "dates_unknown", false)

    %{
      name: Map.get(trip_payload, "name"),
      status: Map.get(trip_payload, "status"),
      dates_unknown: dates_unknown,
      start_date: parse_date(Map.get(trip_payload, "start_date")),
      end_date: parse_date(Map.get(trip_payload, "end_date")),
      duration: Map.get(trip_payload, "duration"),
      currency: Map.get(trip_payload, "currency"),
      people_count: Map.get(trip_payload, "people_count"),
      private: Map.get(trip_payload, "private"),
      author_id: tombstone.author_id || Map.get(trip_payload, "author_id")
    }
  end

  defp restore_trip_associations(payload, %Trip{} = trip) do
    restore_destinations(trip, Map.get(payload, "destinations", []))
    hotel_ids = restore_accommodations(trip, Map.get(payload, "accommodations", []))
    restore_transfers(trip, Map.get(payload, "transfers", []))
    activity_ids = restore_activities(trip, Map.get(payload, "activities", []))

    Enum.each(Map.get(payload, "activity_routes", []), fn preference ->
      %ActivityRoutePreference{
        trip_id: trip.id,
        mode: preference["mode"],
        from_activity_id: Map.fetch!(activity_ids, preference["from"]),
        to_activity_id: Map.fetch!(activity_ids, preference["to"])
      }
      |> insert_or_rollback()
    end)

    Enum.each(Map.get(payload, "hotel_routes", []), fn preference ->
      %HotelRoutePreference{
        trip_id: trip.id,
        mode: preference["mode"],
        direction: preference["direction"],
        accommodation_id: Map.fetch!(hotel_ids, preference["hotel"]),
        activity_id: Map.fetch!(activity_ids, preference["activity"])
      }
      |> insert_or_rollback()
    end)

    restore_day_expenses(trip, Map.get(payload, "day_expenses", []))
    restore_notes(trip, Map.get(payload, "notes", []))
    Journals.restore_volume(trip, payload["journal"])
    Journals.restore(trip, Map.get(payload, "journal_entries", []))
    restore_budget_categories(trip, Map.fetch!(payload, "budget_categories"))
    restore_standalone_expenses(trip, Map.get(payload, "expenses", []))
  end

  defp restore_destinations(%Trip{} = trip, destinations) do
    Enum.each(destinations, fn destination ->
      %Destination{
        trip_id: trip.id,
        city_id: Map.get(destination, "city_id"),
        start_day: Map.get(destination, "start_day"),
        end_day: Map.get(destination, "end_day")
      }
      |> insert_or_rollback()
    end)
  end

  defp restore_accommodations(%Trip{} = trip, accommodations) do
    Map.new(accommodations, fn accommodation ->
      record =
        %Accommodation{
          trip_id: trip.id,
          name: Map.get(accommodation, "name"),
          link: Map.get(accommodation, "link"),
          location: restore_location(accommodation),
          note: Map.get(accommodation, "note"),
          start_day: Map.get(accommodation, "start_day"),
          end_day: Map.get(accommodation, "end_day")
        }
        |> insert_or_rollback()

      Photos.restore(record, :accommodation_id, Map.get(accommodation, "photos", []))
      restore_expense_for(trip, record, Map.get(accommodation, "expense"), :accommodation_id)
      {accommodation["original_id"], record.id}
    end)
  end

  defp restore_transfers(%Trip{} = trip, transfers) do
    Enum.each(transfers, fn transfer ->
      record =
        %Transfer{
          trip_id: trip.id,
          day_index: Map.get(transfer, "day_index"),
          transport_mode: Map.get(transfer, "transport_mode"),
          departure_time: parse_datetime(Map.get(transfer, "departure_time")),
          arrival_time: parse_datetime(Map.get(transfer, "arrival_time")),
          note: Map.get(transfer, "note"),
          vessel_number: Map.get(transfer, "vessel_number"),
          carrier: Map.get(transfer, "carrier"),
          departure_station: Map.get(transfer, "departure_station"),
          departure_location: restore_location(%{"location" => transfer["departure_location"]}),
          arrival_location: restore_location(%{"location" => transfer["arrival_location"]}),
          arrival_station: Map.get(transfer, "arrival_station"),
          departure_city_id: Map.get(transfer, "departure_city_id"),
          arrival_city_id: Map.get(transfer, "arrival_city_id")
        }
        |> insert_or_rollback()

      Photos.restore(record, :transfer_id, Map.get(transfer, "photos", []))
      restore_expense_for(trip, record, Map.get(transfer, "expense"), :transfer_id)
    end)
  end

  defp restore_activities(%Trip{} = trip, activities) do
    Map.new(activities, fn activity ->
      record =
        %Activity{
          trip_id: trip.id,
          name: Map.get(activity, "name"),
          day_index: Map.get(activity, "day_index"),
          priority: Map.get(activity, "priority"),
          link: Map.get(activity, "link"),
          location: restore_location(activity),
          description: Map.get(activity, "description"),
          rank: Map.get(activity, "rank")
        }
        |> insert_or_rollback()

      Photos.restore(record, :activity_id, Map.get(activity, "photos", []))
      restore_expense_for(trip, record, Map.get(activity, "expense"), :activity_id)
      {activity["original_id"], record.id}
    end)
  end

  defp restore_day_expenses(%Trip{} = trip, day_expenses) do
    Enum.each(day_expenses, fn day_expense ->
      record =
        %DayExpense{
          trip_id: trip.id,
          name: Map.get(day_expense, "name"),
          link: Map.get(day_expense, "link"),
          day_index: Map.get(day_expense, "day_index"),
          rank: Map.get(day_expense, "rank")
        }
        |> insert_or_rollback()

      restore_expense_for(trip, record, Map.get(day_expense, "expense"), :day_expense_id)
    end)
  end

  defp restore_notes(%Trip{} = trip, notes) do
    legacy? = Enum.any?(notes, &Map.has_key?(&1, "day_index"))
    rank_step = div(2_147_483_647, length(notes) + 1)

    notes
    |> Enum.with_index(1)
    |> Enum.each(fn {note, index} ->
      %Note{
        trip_id: trip.id,
        title: Map.get(note, "title"),
        text: Map.get(note, "text"),
        rank: if(legacy?, do: index * rank_step, else: Map.get(note, "rank"))
      }
      |> insert_or_rollback()
    end)
  end

  defp restore_budget_categories(%Trip{} = trip, categories) do
    Enum.each(categories, fn category ->
      restored_category = restore_budget_category(trip, category)

      if Map.get(category, "recalculated", false) do
        restored_category
        |> Ecto.Changeset.change(recalculated: true)
        |> Repo.update!()
      end

      Enum.each(Map.get(category, "actual_expenses", []), fn expense ->
        %Expense{
          trip_id: trip.id,
          budget_category_id: restored_category.id,
          budget_role: Expense.budget_role_actual(),
          name: Map.get(expense, "name"),
          price: parse_money(Map.get(expense, "price"))
        }
        |> insert_or_rollback()
      end)
    end)
  end

  defp restore_budget_category(%Trip{} = trip, %{"kind" => "food"} = category) do
    attrs = %{
      estimated_expense: restored_estimate_attrs(trip, category),
      food_setting: restored_food_setting_attrs(trip, category)
    }

    case BudgetCategories.create_food_budget_category_with_repo(Repo, trip, attrs) do
      {:ok, restored_category} -> restored_category
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  defp restore_budget_category(%Trip{} = trip, category) do
    %BudgetCategory{trip_id: trip.id}
    |> BudgetCategory.changeset(%{
      name: Map.get(category, "name"),
      kind: BudgetCategory.kind_general(),
      trip_id: trip.id,
      estimated_expense: restored_estimate_attrs(trip, category)
    })
    |> insert_or_rollback()
  end

  defp restored_estimate_attrs(trip, category) do
    expense = Map.get(category, "estimated_expense", %{})

    %{
      name: Map.get(expense, "name") || Map.get(category, "name"),
      price: parse_money(Map.get(expense, "price")) || Money.new(trip.currency, 0),
      trip_id: trip.id,
      budget_role: Expense.budget_role_estimate()
    }
  end

  defp restored_food_setting_attrs(trip, category) do
    food_setting = Map.get(category, "food_setting") || %{}

    %{
      price_per_day:
        parse_money(Map.get(food_setting, "price_per_day")) || Money.new(trip.currency, 0),
      days_count: Map.get(food_setting, "days_count") || trip.duration,
      people_count: Map.get(food_setting, "people_count") || trip.people_count,
      calculation_mode:
        Map.get(food_setting, "calculation_mode") ||
          BudgetCategoryFoodSetting.calculation_mode_per_day()
    }
  end

  defp restore_standalone_expenses(%Trip{} = trip, expenses) do
    Enum.each(expenses, fn expense ->
      %Expense{
        trip_id: trip.id,
        name: Map.get(expense, "name"),
        price: parse_money(Map.get(expense, "price"))
      }
      |> insert_or_rollback()
    end)
  end

  defp restore_expense_for(%Trip{} = trip, parent, expense, foreign_key) do
    if expense do
      %Expense{
        trip_id: trip.id,
        name: Map.get(expense, "name"),
        price: parse_money(Map.get(expense, "price"))
      }
      |> Map.put(foreign_key, parent.id)
      |> insert_or_rollback()
    end
  end

  defp insert_or_rollback(changeset_or_struct) do
    case Repo.insert(changeset_or_struct) do
      {:ok, record} -> record
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  defp delete_or_rollback(record) do
    case Repo.delete(record) do
      {:ok, record} -> record
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  defp money_to_payload(%Money{} = money) do
    %{
      "amount" => money.amount,
      "currency" => to_string(money.currency)
    }
  end

  defp money_to_payload(nil), do: nil

  defp date_to_iso(%Date{} = date), do: Date.to_iso8601(date)
  defp date_to_iso(_), do: nil

  defp datetime_to_iso(%DateTime{} = datetime), do: DateTime.to_iso8601(datetime)
  defp datetime_to_iso(_), do: nil

  defp parse_money(%{"amount" => amount, "currency" => currency}) do
    Money.new(currency, amount)
  end

  defp parse_money(_), do: nil

  defp parse_date(nil), do: nil

  defp parse_date(date) when is_binary(date) do
    case Date.from_iso8601(date) do
      {:ok, parsed} -> parsed
      _ -> nil
    end
  end

  defp parse_datetime(nil), do: nil

  defp parse_datetime(datetime) when is_binary(datetime) do
    case DateTime.from_iso8601(datetime) do
      {:ok, parsed, _} -> parsed
      _ -> nil
    end
  end
end
