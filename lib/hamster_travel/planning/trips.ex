defmodule HamsterTravel.Planning.Trips do
  @moduledoc false

  import Ecto.Query, warn: false

  use Gettext, backend: HamsterTravel.Utilities.Gettext

  alias Ecto.Multi

  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Geo
  alias HamsterTravel.Social

  alias HamsterTravel.Planning.{
    Accommodations,
    Activities,
    BudgetCategories,
    Common,
    DayExpenses,
    Destinations,
    Graveyard,
    Location,
    Note,
    Notes,
    Policy,
    PubSub,
    Transfer,
    Transfers,
    Trip,
    TripParticipant,
    TripTombstone
  }

  alias HamsterTravel.Planning.{
    Accommodation,
    Activity,
    ActivityRoutePreference,
    BookmarkedPlace,
    BudgetCategory,
    DayExpense,
    Destination,
    Expense,
    HotelRoutePreference
  }

  alias HamsterTravel.Planning.TripCover

  alias HamsterTravel.Repo

  @default_page_size 12
  @day_move_types [:destinations, :accommodations, :transfers, :activities, :day_expenses]

  def list_plans(user \\ nil) do
    user
    |> plans_query()
    |> Repo.all()
    |> trip_preloading()
  end

  def list_plans_paginated(
        user \\ nil,
        page \\ 1,
        page_size \\ @default_page_size,
        search_query \\ nil
      ) do
    user
    |> plans_query()
    |> apply_search_query(search_query)
    |> paginate(page, page_size, &trip_preloading/1)
  end

  def list_drafts(user) do
    user
    |> drafts_query()
    |> Repo.all()
    |> trip_preloading()
  end

  def destination_country_codes(%User{id: user_id}, today) do
    planned = Trip.planned()

    from(t in Trip,
      join: city in assoc(t, :cities),
      left_join: tp in assoc(t, :trip_participants),
      on: tp.user_id == ^user_id,
      where: t.author_id == ^user_id or not is_nil(tp.id),
      where:
        t.status == ^Trip.draft() or
          (t.status == ^planned and (t.dates_unknown or t.end_date >= ^today)),
      distinct: true,
      select: {city.country_code, t.status}
    )
    |> Repo.all()
    |> Enum.reduce(%{}, fn
      {iso, ^planned}, destinations -> Map.put(destinations, iso, :planned)
      {iso, _draft}, destinations -> Map.put_new(destinations, iso, :draft)
    end)
  end

  def list_drafts_paginated(user, page \\ 1, page_size \\ @default_page_size, search_query \\ nil) do
    user
    |> drafts_query()
    |> apply_search_query(search_query)
    |> paginate(page, page_size, &trip_preloading/1)
  end

  defp plans_query(user) do
    query =
      from t in Trip,
        where: t.status in [^Trip.planned(), ^Trip.finished()],
        order_by: [
          asc: t.status,
          desc: t.start_date
        ]

    query
    |> Policy.user_plans_scope(user)
  end

  defp drafts_query(user) do
    query =
      from t in Trip,
        where: t.status == ^Trip.draft(),
        order_by: [
          asc: t.name
        ]

    query
    |> Policy.user_drafts_scope(user)
  end

  defp apply_search_query(query, search_query) do
    case to_prefix_tsquery(search_query) do
      nil ->
        query

      tsquery ->
        query
        |> where(
          [t],
          fragment(
            "(setweight(to_tsvector('simple', coalesce(?, '')), 'A') || setweight(to_tsvector('simple', coalesce(?, '')), 'B')) @@ to_tsquery('simple', ?)",
            t.name,
            t.search_text,
            ^tsquery
          )
        )
        |> prepend_order_by(
          [t],
          desc:
            fragment(
              "ts_rank_cd((setweight(to_tsvector('simple', coalesce(?, '')), 'A') || setweight(to_tsvector('simple', coalesce(?, '')), 'B')), to_tsquery('simple', ?))",
              t.name,
              t.search_text,
              ^tsquery
            )
        )
    end
  end

  defp to_prefix_tsquery(search_query) when is_binary(search_query) do
    search_query
    |> String.trim()
    |> String.split(~r/\s+/u, trim: true)
    |> Enum.map(&sanitize_search_token/1)
    |> Enum.reject(&(&1 == ""))
    |> case do
      [] -> nil
      tokens -> Enum.map_join(tokens, " & ", &"#{&1}:*")
    end
  end

  defp to_prefix_tsquery(_), do: nil

  defp sanitize_search_token(token) do
    String.replace(token, ~r/[^\p{L}\p{N}]/u, "")
  end

  def list_profile_finished_trips(%User{} = user) do
    from(t in Trip,
      left_join: tp in TripParticipant,
      on: tp.trip_id == t.id,
      where: t.status == ^Trip.finished() and (t.author_id == ^user.id or tp.user_id == ^user.id),
      distinct: true
    )
    |> Repo.all()
    |> Repo.preload([
      :countries,
      :cities,
      :expenses,
      destinations: [city: :country],
      accommodations: :location,
      activities: :location
    ])
  end

  def get_trip(id) do
    Trip
    |> Repo.get(id)
    |> single_trip_preloading()
  end

  def get_trip!(id) do
    Trip
    |> Repo.get!(id)
    |> single_trip_preloading()
  end

  # when there is no current user then we show only public trips
  def fetch_trip!(slug, nil) do
    query =
      from t in Trip,
        where: t.slug == ^slug and t.private == false

    query
    |> Repo.one!()
    |> single_trip_preloading()
  end

  # when current user is present then we show public trips and user's private trips
  def fetch_trip!(slug, user) do
    query =
      from t in Trip,
        where: t.slug == ^slug

    query
    |> Policy.user_trip_visibility_scope(user)
    |> Repo.one!()
    |> single_trip_preloading()
  end

  def trip_changeset(params) do
    Trip.changeset(%Trip{}, params)
  end

  def new_trip(%Trip{} = trip) do
    name = "#{trip.name} (#{gettext("Copy")})"

    Trip.changeset(
      struct(Trip, %{
        name: name,
        status: trip.status,
        dates_unknown: trip.dates_unknown,
        start_date: trip.start_date,
        end_date: trip.end_date,
        duration: trip.duration,
        currency: trip.currency,
        people_count: trip.people_count,
        private: trip.private
      }),
      %{}
    )
  end

  def new_trip(params) when is_map(params) do
    params =
      Map.merge(
        %{status: Trip.planned(), people_count: 2, private: false, currency: "EUR"},
        params
      )

    Trip.changeset(
      struct(Trip, params),
      %{}
    )
  end

  def create_trip(attrs \\ %{}, user) do
    Multi.new()
    |> Multi.insert(:trip, Trip.changeset(%Trip{author_id: user.id}, attrs))
    |> Multi.run(:food_budget_category, fn repo, %{trip: trip} ->
      BudgetCategories.create_food_budget_category_with_repo(repo, trip)
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{trip: trip}} ->
        {:ok, trip}

      {:error, :trip, changeset, _} ->
        {:error, changeset}

      {:error, :food_budget_category, changeset, _} ->
        {:error, changeset}
    end
  end

  def create_trip(attrs, user, %Trip{} = source_trip) do
    source_trip = single_trip_preloading(source_trip)

    Multi.new()
    |> Multi.insert(:trip, Trip.changeset(%Trip{author_id: user.id}, attrs))
    |> Multi.run(:copy_associations, fn repo, %{trip: trip} ->
      case copy_trip_associations(repo, trip, source_trip) do
        :ok -> {:ok, trip}
        {:error, changeset} -> {:error, changeset}
      end
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{trip: trip}} ->
        {:ok, trip}

      {:error, :trip, changeset, _} ->
        {:error, changeset}

      {:error, :copy_associations, changeset, _} ->
        {:error, changeset}
    end
  end

  def update_trip(%Trip{} = trip, attrs) do
    Repo.transaction(fn ->
      case Repo.update(Trip.changeset(trip, attrs)) do
        {:ok, updated_trip} ->
          updated_trip =
            updated_trip
            |> Destinations.maybe_adjust_for_duration(trip)
            |> Accommodations.maybe_adjust_for_duration(trip)
            |> BudgetCategories.maybe_adjust_food_category_for_duration(trip)

          case BudgetCategories.maybe_recalculate_after_trip_finished(updated_trip, trip) do
            {:ok, updated_trip} -> updated_trip
            {:error, changeset} -> Repo.rollback(changeset)
          end

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def move_day(%Trip{} = _trip, _from_day_index, _to_day_index, nil, _item_types),
    do: {:error, "Unauthorized"}

  def move_day(%Trip{} = trip, from_day_index, to_day_index, %User{} = user, item_types) do
    item_types = if item_types == :all, do: @day_move_types, else: item_types

    with :ok <- Policy.authorize_edit(trip, user),
         :ok <- Common.validate_day_index_in_trip_duration(from_day_index, trip.duration),
         :ok <- Common.validate_day_index_in_trip_duration(to_day_index, trip.duration),
         :ok <- validate_day_move_types(item_types) do
      if from_day_index == to_day_index do
        {:ok, get_trip!(trip.id)}
      else
        {day, order} = 0..(trip.duration - 1) |> Enum.to_list() |> List.pop_at(from_day_index)
        order = List.insert_at(order, to_day_index, day)
        reorder_days(trip, Map.new(item_types, &{&1, order}), user)
      end
    end
  end

  def reorder_days(%Trip{}, _orders, nil), do: {:error, "Unauthorized"}

  def reorder_days(%Trip{id: trip_id}, orders, %User{} = user) when is_map(orders) do
    Repo.transaction(fn ->
      trip = Repo.one!(from t in Trip, where: t.id == ^trip_id, lock: "FOR UPDATE")

      with :ok <- Policy.authorize_edit(trip, user),
           :ok <- validate_day_orders(orders, trip.duration) do
        trip = single_trip_preloading(trip)

        Enum.each(orders, fn {type, order} ->
          day_positions = order |> Enum.with_index() |> Map.new()
          Enum.each(Map.fetch!(trip, type), &reorder_day_record(&1, day_positions))
        end)

        get_trip!(trip_id)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> PubSub.broadcast([:trip, :updated], trip_id)
  end

  def update_trip_cover(%Trip{} = trip, %Plug.Upload{} = upload) do
    with {:ok, file_name} <- TripCover.store({upload, trip}) do
      cover = %{
        file_name: file_name,
        updated_at: next_cover_timestamp(trip.cover)
      }

      Repo.update(Ecto.Changeset.change(trip, cover: cover))
    end
  end

  defp next_cover_timestamp(cover) do
    now = NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second)

    case cover do
      %{updated_at: %NaiveDateTime{} = previous} ->
        Enum.max([now, NaiveDateTime.add(previous, 1)], NaiveDateTime)

      _ ->
        now
    end
  end

  def delete_trip(%Trip{} = trip) do
    Repo.transaction(fn ->
      trip = single_trip_preloading(trip)
      Graveyard.create_trip_tombstone!(trip)

      from(e in Expense, where: e.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(d in Destination, where: d.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(a in Accommodation, where: a.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(t in Transfer, where: t.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(a in Activity, where: a.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(de in DayExpense, where: de.trip_id == ^trip.id)
      |> Repo.delete_all()

      from(n in Note, where: n.trip_id == ^trip.id)
      |> Repo.delete_all()

      Repo.delete(trip)
    end)
    |> case do
      {:ok, {:ok, deleted_trip}} -> {:ok, deleted_trip}
      {:ok, {:error, changeset}} -> {:error, changeset}
      {:error, reason} -> {:error, reason}
    end
  end

  def restore_trip_from_tombstone(%TripTombstone{} = tombstone) do
    Graveyard.restore_trip_from_tombstone(tombstone)
  end

  def restore_trip_from_tombstone(tombstone_id) when is_binary(tombstone_id) do
    Graveyard.restore_trip_from_tombstone(tombstone_id)
  end

  def change_trip(%Trip{} = trip, attrs \\ %{}) do
    Trip.changeset(trip, attrs)
  end

  def add_trip_participant(%Trip{} = trip, %User{} = actor, participant_id)
      when is_binary(participant_id) do
    trip = preload_trip_participants(trip)

    with :ok <- authorize_participant_management(trip, actor),
         :ok <- validate_addable_participant(trip, participant_id),
         {:ok, _trip_participant} <- create_trip_participant(trip, participant_id) do
      {:ok, get_trip!(trip.id)}
    end
  end

  def remove_trip_participant(%Trip{} = trip, %User{} = actor, participant_id)
      when is_binary(participant_id) do
    trip = preload_trip_participants(trip)

    with :ok <- authorize_participant_removal(trip, actor, participant_id),
         {:ok, _trip_participant} <- delete_trip_participant(trip, participant_id) do
      {:ok, get_trip!(trip.id)}
    end
  end

  defp trip_preloading(query) do
    query
    |> Repo.preload([
      :author,
      :countries,
      :expenses,
      budget_categories: BudgetCategories.trip_preloading_query(),
      trip_participants: :user,
      destinations: Destinations.preloading_query()
    ])
  end

  defp single_trip_preloading(query) do
    query
    |> Repo.preload([
      :author,
      :countries,
      :expenses,
      budget_categories: BudgetCategories.trip_preloading_query(),
      trip_participants: :user,
      accommodations: [:expense, :location],
      day_expenses: DayExpenses.preloading_query(),
      activities: Activities.preloading_query(),
      bookmarked_places: :location,
      notes: Notes.preloading_query(),
      destinations: Destinations.preloading_query(),
      transfers: Transfers.preloading_query(),
      photos: from(p in HamsterTravel.Planning.Photo, order_by: [asc: p.inserted_at, asc: p.id])
    ])
  end

  defp preload_trip_participants(%Trip{} = trip) do
    Repo.preload(trip, trip_participants: :user)
  end

  defp validate_day_move_types([]), do: {:error, gettext("Select at least one item type.")}

  defp validate_day_move_types(item_types) when is_list(item_types) do
    if Enum.all?(item_types, &(&1 in @day_move_types)),
      do: :ok,
      else: {:error, "Invalid item types"}
  end

  defp validate_day_move_types(_item_types), do: {:error, "Invalid item types"}

  defp validate_day_orders(orders, duration) do
    days = Enum.to_list(0..(duration - 1))

    with :ok <- validate_day_move_types(Map.keys(orders)) do
      if Enum.all?(orders, fn {_type, order} -> is_list(order) and Enum.sort(order) === days end) do
        :ok
      else
        {:error, :invalid_day_order}
      end
    end
  end

  defp reorder_day_record(%Destination{} = destination, day_positions) do
    last_trip_day = map_size(day_positions) - 1
    last_covered_day = min(destination.end_day, last_trip_day)

    if destination.start_day <= last_covered_day do
      ranges =
        destination.start_day..last_covered_day
        |> Enum.map(&Map.fetch!(day_positions, &1))
        |> Enum.sort()
        |> Enum.reduce([], fn day, ranges -> add_destination_range(ranges, day, day) end)

      ranges =
        if destination.end_day > last_trip_day do
          add_destination_range(ranges, last_trip_day + 1, destination.end_day)
        else
          ranges
        end

      [{start_day, end_day} | remaining_ranges] = Enum.reverse(ranges)
      save_day_record(destination, %{start_day: start_day, end_day: end_day})

      Enum.each(remaining_ranges, fn {start_day, end_day} ->
        %Destination{city_id: destination.city_id, trip_id: destination.trip_id}
        |> save_day_record(%{start_day: start_day, end_day: end_day})
      end)
    end
  end

  defp reorder_day_record(%Accommodation{} = accommodation, day_positions) do
    start_day = Map.get(day_positions, accommodation.start_day, accommodation.start_day)
    end_day = Map.get(day_positions, accommodation.end_day, accommodation.end_day)

    save_day_record(accommodation, %{
      start_day: min(start_day, end_day),
      end_day: max(start_day, end_day)
    })
  end

  defp reorder_day_record(record, day_positions) do
    day_index = Map.get(day_positions, record.day_index, record.day_index)
    save_day_record(record, %{day_index: day_index})
  end

  defp add_destination_range([{start_day, previous_end} | rest], first, last)
       when first == previous_end + 1,
       do: [{start_day, last} | rest]

  defp add_destination_range(ranges, first, last), do: [{first, last} | ranges]

  defp save_day_record(%module{} = record, attrs) do
    if Map.take(record, Map.keys(attrs)) != attrs do
      case Repo.insert_or_update(module.changeset(record, attrs)) do
        {:ok, _record} -> :ok
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end
  end

  defp paginate(query, page, page_size, preload_callback) when is_function(preload_callback, 1) do
    page = normalize_page(page)
    page_size = normalize_page_size(page_size)
    total_entries = Repo.aggregate(query, :count, :id)
    total_pages = total_pages(total_entries, page_size)
    current_page = min(page, total_pages)

    entries =
      query
      |> limit(^page_size)
      |> offset(^((current_page - 1) * page_size))
      |> Repo.all()
      |> preload_callback.()

    %{
      entries: entries,
      page: current_page,
      page_size: page_size,
      total_entries: total_entries,
      total_pages: total_pages
    }
  end

  defp normalize_page(page) when is_integer(page) and page > 0, do: page
  defp normalize_page(_), do: 1

  defp normalize_page_size(page_size) when is_integer(page_size) and page_size > 0, do: page_size
  defp normalize_page_size(_), do: @default_page_size

  defp total_pages(total_entries, page_size) do
    max(1, div(total_entries + page_size - 1, page_size))
  end

  defp authorize_participant_management(%Trip{} = trip, %User{} = actor) do
    if Policy.participant?(trip, actor) do
      :ok
    else
      {:error, :not_participant}
    end
  end

  defp validate_addable_participant(%Trip{} = trip, participant_id) do
    participant_ids =
      trip.trip_participants
      |> Enum.map(& &1.user_id)
      |> Kernel.++([trip.author_id])

    author_friend_ids = Social.list_friend_ids(trip.author_id)

    cond do
      participant_id == trip.author_id ->
        {:error, :author_cannot_be_added}

      participant_id in participant_ids ->
        {:error, :already_participant}

      participant_id not in author_friend_ids ->
        {:error, :not_in_author_friend_circle}

      true ->
        :ok
    end
  end

  defp create_trip_participant(%Trip{} = trip, participant_id) do
    %TripParticipant{}
    |> TripParticipant.changeset(%{trip_id: trip.id, user_id: participant_id})
    |> Repo.insert()
    |> case do
      {:ok, trip_participant} ->
        {:ok, trip_participant}

      {:error, changeset} ->
        cond do
          has_constraint_error?(changeset, :trip_id, :foreign) ->
            {:error, :trip_not_found}

          has_constraint_error?(changeset, :user_id, :foreign) ->
            {:error, :user_not_found}

          true ->
            {:error, changeset}
        end
    end
  end

  defp authorize_participant_removal(%Trip{} = trip, %User{} = actor, participant_id) do
    cond do
      participant_id == trip.author_id ->
        {:error, :cannot_remove_author}

      actor.id == trip.author_id ->
        :ok

      actor.id == participant_id and Policy.participant?(trip, actor) ->
        :ok

      true ->
        {:error, :not_allowed}
    end
  end

  defp delete_trip_participant(%Trip{} = trip, participant_id) do
    case Repo.get_by(TripParticipant, trip_id: trip.id, user_id: participant_id) do
      %TripParticipant{} = trip_participant ->
        Repo.delete(trip_participant)

      nil ->
        {:error, :not_found}
    end
  end

  defp has_constraint_error?(%Ecto.Changeset{} = changeset, field, constraint_type) do
    Enum.any?(changeset.errors, fn
      {^field, {_message, opts}} -> Keyword.get(opts, :constraint) == constraint_type
      _ -> false
    end)
  end

  defp copy_trip_associations(repo, %Trip{} = trip, %Trip{} = source_trip) do
    with :ok <- copy_destinations(repo, trip, source_trip.destinations),
         {:ok, hotel_ids} <- copy_accommodations(repo, trip, source_trip.accommodations),
         :ok <- copy_transfers(repo, trip, source_trip.transfers),
         {:ok, activity_ids} <- copy_activities(repo, trip, source_trip.activities),
         :ok <- copy_activity_routes(repo, trip, source_trip.id, activity_ids),
         :ok <- copy_hotel_routes(repo, trip, source_trip.id, hotel_ids, activity_ids),
         :ok <- copy_day_expenses(repo, trip, source_trip.day_expenses),
         :ok <- copy_notes(repo, trip, source_trip.notes),
         :ok <- copy_bookmarked_places(repo, trip, source_trip.bookmarked_places),
         :ok <- copy_food_budget_category(repo, trip, source_trip.budget_categories),
         :ok <- copy_budget_categories(repo, trip, source_trip.budget_categories),
         :ok <- copy_standalone_expenses(repo, trip, source_trip.expenses) do
      :ok
    else
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp copy_destinations(repo, %Trip{} = trip, destinations) do
    destinations
    |> Enum.reduce_while(:ok, fn destination, :ok ->
      %Destination{
        trip_id: trip.id,
        city_id: destination.city_id,
        start_day: destination.start_day,
        end_day: destination.end_day
      }
      |> repo.insert()
      |> case do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_accommodations(repo, %Trip{} = trip, accommodations) do
    accommodations
    |> Enum.reduce_while({:ok, %{}}, fn accommodation, {:ok, ids} ->
      %Accommodation{
        trip_id: trip.id,
        name: accommodation.name,
        location: Location.copy(accommodation.location),
        link: accommodation.link,
        note: accommodation.note,
        start_day: accommodation.start_day,
        end_day: accommodation.end_day
      }
      |> repo.insert()
      |> case do
        {:ok, record} ->
          HamsterTravel.Planning.Photos.copy_entity(accommodation.id, record, :accommodation_id)

          case copy_expense_for(repo, trip, accommodation.expense, :accommodation_id, record.id) do
            :ok -> {:cont, {:ok, Map.put(ids, accommodation.id, record.id)}}
            {:error, changeset} -> {:halt, {:error, changeset}}
          end

        {:error, changeset} ->
          {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_transfers(repo, %Trip{} = trip, transfers) do
    transfers
    |> Enum.reduce_while(:ok, fn transfer, :ok ->
      %Transfer{
        trip_id: trip.id,
        day_index: transfer.day_index,
        transport_mode: transfer.transport_mode,
        departure_time: transfer.departure_time,
        arrival_time: transfer.arrival_time,
        note: transfer.note,
        vessel_number: transfer.vessel_number,
        carrier: transfer.carrier,
        departure_station: transfer.departure_station,
        departure_location: Location.copy(transfer.departure_location),
        arrival_location: Location.copy(transfer.arrival_location),
        arrival_station: transfer.arrival_station,
        departure_city_id: transfer.departure_city_id,
        arrival_city_id: transfer.arrival_city_id
      }
      |> repo.insert()
      |> case do
        {:ok, record} ->
          HamsterTravel.Planning.Photos.copy_entity(transfer.id, record, :transfer_id)

          case copy_expense_for(repo, trip, transfer.expense, :transfer_id, record.id) do
            :ok -> {:cont, :ok}
            {:error, changeset} -> {:halt, {:error, changeset}}
          end

        {:error, changeset} ->
          {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_activities(repo, %Trip{} = trip, activities) do
    activities
    |> Enum.reduce_while({:ok, %{}}, fn activity, {:ok, ids} ->
      %Activity{
        trip_id: trip.id,
        name: activity.name,
        location: Location.copy(activity.location),
        day_index: activity.day_index,
        priority: activity.priority,
        link: activity.link,
        description: activity.description,
        rank: activity.rank
      }
      |> repo.insert()
      |> case do
        {:ok, record} ->
          HamsterTravel.Planning.Photos.copy_entity(activity.id, record, :activity_id)

          case copy_expense_for(repo, trip, activity.expense, :activity_id, record.id) do
            :ok -> {:cont, {:ok, Map.put(ids, activity.id, record.id)}}
            {:error, changeset} -> {:halt, {:error, changeset}}
          end

        {:error, changeset} ->
          {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_activity_routes(repo, trip, source_id, ids) do
    ActivityRoutePreference
    |> where([p], p.trip_id == ^source_id)
    |> repo.all()
    |> Enum.each(fn preference ->
      repo.insert!(%ActivityRoutePreference{
        trip_id: trip.id,
        mode: preference.mode,
        from_activity_id: Map.fetch!(ids, preference.from_activity_id),
        to_activity_id: Map.fetch!(ids, preference.to_activity_id)
      })
    end)

    :ok
  end

  defp copy_hotel_routes(repo, trip, source_id, hotels, activities) do
    HotelRoutePreference
    |> where([p], p.trip_id == ^source_id)
    |> repo.all()
    |> Enum.each(fn preference ->
      repo.insert!(%HotelRoutePreference{
        trip_id: trip.id,
        mode: preference.mode,
        direction: preference.direction,
        accommodation_id: Map.fetch!(hotels, preference.accommodation_id),
        activity_id: Map.fetch!(activities, preference.activity_id)
      })
    end)

    :ok
  end

  defp copy_day_expenses(repo, %Trip{} = trip, day_expenses) do
    day_expenses
    |> Enum.reduce_while(:ok, fn day_expense, :ok ->
      %DayExpense{
        trip_id: trip.id,
        name: day_expense.name,
        link: day_expense.link,
        day_index: day_expense.day_index,
        rank: day_expense.rank
      }
      |> repo.insert()
      |> case do
        {:ok, record} ->
          case copy_expense_for(repo, trip, day_expense.expense, :day_expense_id, record.id) do
            :ok -> {:cont, :ok}
            {:error, changeset} -> {:halt, {:error, changeset}}
          end

        {:error, changeset} ->
          {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_notes(repo, %Trip{} = trip, notes) do
    notes
    |> Enum.reduce_while(:ok, fn note, :ok ->
      %Note{
        trip_id: trip.id,
        title: note.title,
        text: note.text,
        rank: note.rank
      }
      |> repo.insert()
      |> case do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_bookmarked_places(repo, trip, places) do
    Enum.reduce_while(places, :ok, fn place, :ok ->
      %BookmarkedPlace{
        trip_id: trip.id,
        name: place.name,
        description: place.description,
        location: Location.copy(place.location)
      }
      |> repo.insert()
      |> case do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_food_budget_category(repo, trip, source_categories) do
    attrs =
      source_categories
      |> Enum.find(&BudgetCategory.food?/1)
      |> food_budget_category_copy_attrs()

    case BudgetCategories.create_food_budget_category_with_repo(repo, trip, attrs) do
      {:ok, _category} -> :ok
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp food_budget_category_copy_attrs(nil), do: %{}

  defp food_budget_category_copy_attrs(%BudgetCategory{} = category) do
    %{
      estimated_expense: %{price: category.estimated_expense.price},
      food_setting: %{
        price_per_day: category.food_setting.price_per_day,
        days_count: category.food_setting.days_count,
        people_count: category.food_setting.people_count,
        calculation_mode: category.food_setting.calculation_mode
      }
    }
  end

  defp copy_budget_categories(repo, %Trip{} = trip, budget_categories) do
    budget_categories
    |> Enum.reject(&BudgetCategory.food?/1)
    |> Enum.reduce_while(:ok, fn category, :ok ->
      %BudgetCategory{
        trip_id: trip.id,
        name: category.name,
        kind: category.kind
      }
      |> repo.insert()
      |> case do
        {:ok, record} ->
          with :ok <-
                 copy_expense_for(
                   repo,
                   trip,
                   category.estimated_expense,
                   :budget_category_id,
                   record.id
                 ),
               :ok <- copy_budget_category_food_setting(repo, category.food_setting, record.id) do
            {:cont, :ok}
          else
            {:error, changeset} -> {:halt, {:error, changeset}}
          end

        {:error, changeset} ->
          {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_budget_category_food_setting(_repo, nil, _budget_category_id), do: :ok

  defp copy_budget_category_food_setting(repo, food_setting, budget_category_id) do
    %HamsterTravel.Planning.BudgetCategoryFoodSetting{
      budget_category_id: budget_category_id,
      price_per_day: food_setting.price_per_day,
      days_count: food_setting.days_count,
      people_count: food_setting.people_count
    }
    |> repo.insert()
    |> case do
      {:ok, _} -> :ok
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp copy_standalone_expenses(repo, %Trip{} = trip, expenses) do
    expenses
    |> Enum.filter(&standalone_expense?/1)
    |> Enum.reduce_while(:ok, fn expense, :ok ->
      %Expense{
        trip_id: trip.id,
        name: expense.name,
        price: expense.price
      }
      |> repo.insert()
      |> case do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp copy_expense_for(_repo, _trip, nil, _foreign_key, _parent_id), do: :ok

  defp copy_expense_for(repo, %Trip{} = trip, %Expense{} = expense, foreign_key, parent_id) do
    %Expense{
      trip_id: trip.id,
      name: expense.name,
      price: expense.price,
      budget_role: expense.budget_role
    }
    |> Map.put(foreign_key, parent_id)
    |> repo.insert()
    |> case do
      {:ok, _} -> :ok
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp standalone_expense?(%Expense{} = expense) do
    is_nil(expense.accommodation_id) and
      is_nil(expense.transfer_id) and
      is_nil(expense.activity_id) and
      is_nil(expense.day_expense_id) and
      is_nil(expense.budget_category_id)
  end

  def preload_itinerary_record(:destination, entity),
    do: Repo.preload(entity, city: Geo.city_preloading_query())

  def preload_itinerary_record(:accommodation, entity),
    do: Repo.preload(entity, [:expense, :location])

  def preload_itinerary_record(:activity, entity),
    do: Repo.preload(entity, [:expense, :location])

  def preload_itinerary_record(:day_expense, entity), do: Repo.preload(entity, [:expense])

  def preload_itinerary_record(:transfer, entity),
    do: Repo.preload(entity, Transfers.preloading_query())

  def preload_trip_countries(trip), do: Repo.preload(trip, :countries)
end
