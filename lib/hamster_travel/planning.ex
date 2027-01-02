defmodule HamsterTravel.Planning do
  @moduledoc """
  The Planning context public API for trips, itineraries, and related records.

  Use these functions to manage trips and their associations.
  """

  use Boundary,
    deps: [HamsterTravel.{Accounts, Geo, Repo, Social, Utilities}],
    exports: [
      Accommodation,
      Activity,
      BookmarkedPlace,
      BudgetCategory,
      BudgetCategoryFoodSetting,
      DayExpense,
      Destination,
      Expense,
      Journal,
      JournalArt,
      JournalImport,
      Journals,
      Location,
      Note,
      Photo,
      Transfer,
      Trip,
      TripParticipant,
      TripTombstone
    ]

  alias HamsterTravel.Accounts
  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Geo
  alias HamsterTravel.Geo.Country

  alias HamsterTravel.Planning.{
    Accommodation,
    Accommodations,
    Activities,
    Activity,
    BookmarkedPlace,
    BookmarkedPlaces,
    BudgetCategories,
    BudgetCategory,
    BudgetReport,
    Common,
    DayExpense,
    DayExpenses,
    Destination,
    Destinations,
    Expense,
    Expenses,
    Note,
    Notes,
    ProfileBudget,
    ProfileCosts,
    ProfileHistory,
    ProfilePlaces,
    Transfer,
    Transfers,
    Trip,
    Trips
  }

  @doc "Finished trips authored or joined by this traveller, in volume order."
  @spec list_journals(User.t()) :: [Trip.t()]
  defdelegate list_journals(user), to: HamsterTravel.Planning.Journals, as: :list

  @spec list_journals(User.t(), [String.t()]) :: [Trip.t()]
  defdelegate list_journals(user, ids), to: HamsterTravel.Planning.Journals, as: :list

  @doc "Trip IDs and shelf numbers for a destination country, newest first."
  @spec country_journal_index(User.t(), String.t()) :: [{String.t(), pos_integer()}]
  defdelegate country_journal_index(user, iso),
    to: HamsterTravel.Planning.Journals,
    as: :country_index

  @doc "Loads the itinerary and the reader's own diary entries."
  @spec fetch_journal!(User.t(), String.t()) :: {Trip.t(), %{non_neg_integer() => String.t()}}
  defdelegate fetch_journal!(user, slug), to: HamsterTravel.Planning.Journals, as: :fetch!

  @doc "Saves a personal entry for a trip day. Clearing the text removes the entry."
  @spec write_journal_entry(User.t(), String.t(), non_neg_integer(), String.t()) :: :ok | :error
  defdelegate write_journal_entry(user, trip_id, day, body),
    to: HamsterTravel.Planning.Journals,
    as: :write

  @spec list_photos(Trip.t()) :: [HamsterTravel.Planning.Photo.t()]
  defdelegate list_photos(trip), to: HamsterTravel.Planning.Photos, as: :list

  @spec add_photo(Trip.t(), User.t() | nil, String.t(), term(), Plug.Upload.t()) ::
          {:ok, HamsterTravel.Planning.Photo.t()} | {:error, term()}
  defdelegate add_photo(trip, user, type, id, upload), to: HamsterTravel.Planning.Photos, as: :add

  @spec delete_photo(Trip.t(), User.t() | nil, term()) ::
          {:ok, HamsterTravel.Planning.Photo.t()} | {:error, term()}
  defdelegate delete_photo(trip, user, id), to: HamsterTravel.Planning.Photos, as: :delete

  @spec photo_entity(Trip.t(), String.t(), term()) :: {:ok, struct(), atom()} | {:error, atom()}
  defdelegate photo_entity(trip, type, id), to: HamsterTravel.Planning.Photos, as: :entity

  @spec entity_photos([HamsterTravel.Planning.Photo.t()], String.t(), integer()) ::
          [HamsterTravel.Planning.Photo.t()]
  defdelegate entity_photos(photos, type, id), to: HamsterTravel.Planning.Photos, as: :for_entity

  @spec photo_url(HamsterTravel.Planning.Photo.t(), atom()) :: String.t()
  defdelegate photo_url(photo, version), to: HamsterTravel.Planning.Photos, as: :url

  @doc "Removes unreferenced files from a rolled-back photo upload."
  @spec discard_photo_upload(HamsterTravel.Planning.Photo.t()) :: :ok
  defdelegate discard_photo_upload(photo), to: HamsterTravel.Planning.Photos, as: :discard_upload

  @doc "Builds the trip map export preview, including places without coordinates."
  @spec map_export(Trip.t()) :: map()
  defdelegate map_export(trip), to: HamsterTravel.Planning.MapExport, as: :build

  @doc "Exports trip locations as an Organic Maps KMZ or a Google My Maps CSV archive."
  @spec export_map(Trip.t(), String.t()) :: {:ok, map()} | {:error, atom()}
  defdelegate export_map(trip, format), to: HamsterTravel.Planning.MapExport, as: :download

  # Trip functions

  @spec list_bookmarked_places(Trip.t()) :: [BookmarkedPlace.t()]
  defdelegate list_bookmarked_places(trip), to: BookmarkedPlaces, as: :list

  @spec create_bookmarked_place(Trip.t(), User.t() | nil, map()) ::
          {:ok, BookmarkedPlace.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_bookmarked_place(trip, user, attrs), to: BookmarkedPlaces, as: :create

  @spec update_bookmarked_place(Trip.t(), User.t() | nil, integer(), map()) ::
          {:ok, BookmarkedPlace.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_bookmarked_place(trip, user, id, attrs), to: BookmarkedPlaces, as: :update

  @spec delete_bookmarked_place(Trip.t(), User.t() | nil, integer()) ::
          {:ok, BookmarkedPlace.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_bookmarked_place(trip, user, id), to: BookmarkedPlaces, as: :delete

  @spec bookmark_place_from_map(Trip.t(), User.t() | nil, map()) ::
          {:ok, BookmarkedPlace.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate bookmark_place_from_map(trip, user, place), to: BookmarkedPlaces, as: :from_map

  @spec change_bookmarked_place(BookmarkedPlace.t(), map()) :: Ecto.Changeset.t()
  def change_bookmarked_place(place, attrs \\ %{}), do: BookmarkedPlace.changeset(place, attrs)

  @doc "Projects map scopes, contextual pins and the active day's activity route."
  @spec activity_map(Trip.t(), map()) :: map()
  defdelegate activity_map(trip, params), to: HamsterTravel.Planning.ActivityMap, as: :build

  @doc "Saves the walking/driving preference for an authorized trip's directed activity pair."
  @spec set_activity_route_mode(Trip.t(), User.t() | nil, integer(), integer(), String.t()) ::
          {:ok, struct()} | {:error, term()}
  defdelegate set_activity_route_mode(trip, user, from_id, to_id, mode),
    to: HamsterTravel.Planning.ActivityMap,
    as: :set_mode

  @doc "Saves the walking/driving mode for a trip's hotel-to-activity or return connection."
  @spec set_hotel_route_mode(
          Trip.t(),
          User.t() | nil,
          integer(),
          integer(),
          String.t(),
          String.t()
        ) ::
          {:ok, struct()} | {:error, term()}
  defdelegate set_hotel_route_mode(trip, user, hotel_id, activity_id, direction, mode),
    to: HamsterTravel.Planning.ActivityMap,
    as: :set_hotel_mode

  @doc "Places an activity on the map while preserving its existing address."
  @spec set_activity_map_location(Trip.t(), User.t() | nil, integer(), map()) ::
          {:ok, Activity.t()} | {:error, term()}
  defdelegate set_activity_map_location(trip, user, activity_id, attrs),
    to: HamsterTravel.Planning.ActivityMap,
    as: :set_location

  @doc "Adds a selected map place to a trip day with its coordinates and default priority."
  @spec add_activity_from_map(Trip.t(), User.t() | nil, integer(), map()) ::
          {:ok, Activity.t()} | {:error, term()}
  defdelegate add_activity_from_map(trip, user, day, place),
    to: HamsterTravel.Planning.ActivityMap,
    as: :add_activity

  @doc """
  Lists planned and finished trips visible to a user.

  Pass `nil` to include only public trips or a `%User{}` to include private trips
  visible by the given user.
  Returns a list of `%Trip{}` structs with associations preloaded.

  ## Examples

      iex> list_plans(user)
      [%Trip{}, ...]
  """
  def list_plans(user \\ nil) do
    Trips.list_plans(user)
  end

  @doc """
  Lists planned and finished trips with pagination metadata.

  Returns a map with `:entries`, `:page`, `:page_size`, `:total_entries`, and `:total_pages`.
  """
  def list_plans_paginated(user \\ nil, page \\ 1, page_size \\ 12, search_query \\ nil) do
    Trips.list_plans_paginated(user, page, page_size, search_query)
  end

  @doc """
  Lists draft trips visible to the given user.

  Pass the author `%User{}` to fetch their drafts.
  Returns a list of `%Trip{}` structs with associations preloaded.

  ## Examples

      iex> list_drafts(user)
      [%Trip{}, ...]
  """
  def list_drafts(user) do
    Trips.list_drafts(user)
  end

  @doc "Personal destinations by country code. Current, future and undated plans take priority over drafts."
  @spec destination_country_codes(User.t(), Date.t()) :: %{String.t() => :planned | :draft}
  defdelegate destination_country_codes(user, today), to: Trips

  @doc """
  Lists draft trips visible to the given user with pagination metadata.

  Returns a map with `:entries`, `:page`, `:page_size`, `:total_entries`, and `:total_pages`.
  """
  def list_drafts_paginated(user, page \\ 1, page_size \\ 12, search_query \\ nil) do
    Trips.list_drafts_paginated(user, page, page_size, search_query)
  end

  @doc """
  Returns trip countries sorted by the number of unique trip days spent in each country.

  Countries with the same day count are sorted by ISO code for deterministic rendering.
  The helper only uses already-loaded associations and never preloads data itself.
  """
  @spec countries_by_trip_days(Trip.t()) :: list(Country.t())
  def countries_by_trip_days(%Trip{} = trip) do
    if Ecto.assoc_loaded?(trip.destinations) do
      trip.destinations
      |> Enum.reduce(%{}, &accumulate_destination_country_days/2)
      |> Enum.sort_by(fn {iso, %{days: days}} -> {-MapSet.size(days), iso} end)
      |> Enum.map(fn {_iso, %{country: country}} -> country end)
    else
      loaded_trip_countries(trip)
    end
  end

  @type profile_stats :: %{
          total_trips: non_neg_integer(),
          countries: non_neg_integer(),
          days_on_the_road: non_neg_integer(),
          total_spent: Money.t() | nil,
          unavailable_expenses: non_neg_integer(),
          budget_rankings: ProfileBudget.rankings(),
          budget_rankings_excluded_trips: non_neg_integer(),
          yearly_trips: [ProfileHistory.trip_year()],
          yearly_spending: [ProfileBudget.spending_year()],
          place_rankings: ProfilePlaces.rankings(),
          cost_rankings: ProfileCosts.rankings(),
          continents: %{String.t() => non_neg_integer()},
          visited_countries:
            list(%{iso: String.t(), iso3: String.t(), name: String.t(), continent: String.t()}),
          visited_cities:
            list(%{name: String.t(), lat: float(), lon: float(), country_iso: String.t()})
        }

  @doc """
  Returns profile stats and visited countries for the given user.

  Fetches completed trips once, including trips the user participated in.
  Spending uses whole-trip budgets in the user's preferred currency, excluding
  category actual entries already represented by reconciled category totals.
  Unconvertible expenses are excluded and counted explicitly. Spending is nil
  when none of the nonzero expenses can be converted. Rankings default to five
  entries; pass `:ranking_limit` to request more.
  """
  @spec profile_stats(User.t() | nil, keyword()) :: profile_stats()
  def profile_stats(user, opts \\ [])

  def profile_stats(nil, _opts) do
    %{
      total_trips: 0,
      countries: 0,
      days_on_the_road: 0,
      total_spent: Money.new(:EUR, 0),
      unavailable_expenses: 0,
      budget_rankings: ProfileBudget.build([], :EUR).rankings,
      budget_rankings_excluded_trips: 0,
      yearly_trips: [],
      yearly_spending: [],
      place_rankings: %{countries: [], cities: []},
      cost_rankings: %{hotels: [], activities: []},
      continents: %{},
      visited_countries: [],
      visited_cities: []
    }
  end

  def profile_stats(%User{} = user, opts) do
    ranking_limit = Keyword.get(opts, :ranking_limit, 5)
    finished_trips = Trips.list_profile_finished_trips(user)

    manually_added_cities =
      user
      |> Accounts.list_visited_cities()
      |> Enum.map(& &1.city)

    countries =
      finished_trips
      |> Enum.flat_map(& &1.countries)
      |> Kernel.++(Enum.map(manually_added_cities, & &1.country))
      |> Enum.uniq_by(& &1.iso)

    visited_countries =
      countries
      |> Enum.map(fn country ->
        %{
          iso: country.iso,
          iso3: country.iso3,
          continent: country.continent,
          name: Geo.country_name(country, user.locale)
        }
      end)
      |> Enum.sort_by(&String.downcase(&1.name))

    visited_cities =
      finished_trips
      |> Enum.flat_map(& &1.cities)
      |> Kernel.++(manually_added_cities)
      |> Enum.uniq_by(& &1.id)
      |> Enum.map(fn city ->
        %{
          name: Geo.city_name(city, user.locale),
          lat: city.lat,
          lon: city.lon,
          country_iso: city.country_code
        }
      end)
      |> Enum.sort_by(&String.downcase(&1.name))

    budget = ProfileBudget.build(finished_trips, user.default_currency || "EUR", ranking_limit)

    %{
      total_trips: length(finished_trips),
      countries: length(visited_countries),
      total_spent: budget.total,
      unavailable_expenses: budget.unavailable_expenses,
      budget_rankings: budget.rankings,
      budget_rankings_excluded_trips: budget.excluded_trips,
      yearly_trips: ProfileHistory.build(finished_trips, user.locale || "en"),
      yearly_spending: budget.yearly_spending,
      place_rankings: ProfilePlaces.build(finished_trips, user.locale || "en", ranking_limit),
      cost_rankings:
        ProfileCosts.build(
          finished_trips,
          user.default_currency || "EUR",
          user.locale || "en",
          ranking_limit
        ),
      continents: Enum.frequencies_by(countries, & &1.continent),
      days_on_the_road:
        Enum.reduce(finished_trips, 0, fn trip, acc ->
          acc + (trip.duration || 0)
        end),
      visited_countries: visited_countries,
      visited_cities: visited_cities
    }
  end

  defp accumulate_destination_country_days(destination, acc) do
    with %Country{iso: iso} = country <- destination_country(destination),
         days when is_list(days) <- destination_days(destination) do
      Map.update(
        acc,
        iso,
        %{country: country, days: MapSet.new(days)},
        fn %{days: existing_days} = country_days ->
          %{country_days | days: MapSet.union(existing_days, MapSet.new(days))}
        end
      )
    else
      _ -> acc
    end
  end

  defp destination_country(%Destination{city: %{country: %Country{} = country}}), do: country

  defp destination_country(_destination), do: nil

  defp destination_days(%Destination{start_day: start_day, end_day: end_day})
       when is_integer(start_day) and is_integer(end_day) and start_day <= end_day do
    Enum.to_list(start_day..end_day)
  end

  defp destination_days(_destination), do: nil

  defp loaded_trip_countries(%Trip{countries: countries}) when is_list(countries) do
    Enum.uniq_by(countries, & &1.iso)
  end

  defp loaded_trip_countries(_trip), do: []

  @doc """
  Fetches a trip by id without raising.

  Pass the trip id as a binary.
  Returns `%Trip{}` with preloaded associations or `nil`.

  ## Examples

      iex> get_trip(trip.id)
      %Trip{}
  """
  def get_trip(id) do
    Trips.get_trip(id)
  end

  @doc """
  Fetches a trip by id and raises if it does not exist.

  Pass the trip id as a binary.
  Returns `%Trip{}` with preloaded associations or raises `Ecto.NoResultsError`.

  ## Examples

      iex> get_trip!(trip.id)
      %Trip{}
  """
  def get_trip!(id) do
    Trips.get_trip!(id)
  end

  @doc """
  Fetches a trip by slug with visibility rules.

  Pass the slug and the current user, or `nil` for public-only access.
  Returns `%Trip{}` with preloaded associations or raises `Ecto.NoResultsError`.

  ## Examples

      iex> fetch_trip!(trip.slug, user)
      %Trip{}
  """
  def fetch_trip!(slug, user) do
    Trips.fetch_trip!(slug, user)
  end

  @doc """
  Builds a changeset for validating a new trip.

  Pass a map of attributes; no defaults are applied.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> trip_changeset(%{"name" => "Rome"})
      %Ecto.Changeset{}
  """
  def trip_changeset(params) do
    Trips.trip_changeset(params)
  end

  @doc """
  Builds a changeset for a new trip with defaults merged in.

  Pass optional attributes to override defaults such as `currency` or `people_count`.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_trip(%{"name" => "Rome"})
      %Ecto.Changeset{}
  """
  def new_trip(params \\ %{}) do
    Trips.new_trip(params)
  end

  @doc """
  Creates a trip for the given author and initializes a default food expense.

  Pass a map of trip attributes and a `%User{}` author.
  Returns `{:ok, %Trip{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_trip(%{"name" => "Rome"}, user)
      {:ok, %Trip{}}
  """
  def create_trip(attrs \\ %{}, user) do
    Trips.create_trip(attrs, user)
  end

  @doc """
  Creates a trip by copying associations from another trip.

  Pass a map of trip attributes, a `%User{}` author, and a source `%Trip{}` to copy.
  Returns `{:ok, %Trip{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_trip(%{"name" => "Rome"}, user, trip)
      {:ok, %Trip{}}
  """
  def create_trip(attrs, user, %Trip{} = source_trip) do
    Trips.create_trip(attrs, user, source_trip)
  end

  @doc """
  Updates a trip and clamps destinations/accommodations when duration changes.

  Pass the existing `%Trip{}` and a map of changes.
  Returns `{:ok, %Trip{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_trip(trip, %{"name" => "New"})
      {:ok, %Trip{}}
  """
  def update_trip(%Trip{} = trip, attrs) do
    Trips.update_trip(trip, attrs)
  end

  @doc """
  Moves one trip day to another position and shifts the selected day-based data accordingly.

  Pass the `%Trip{}`, source day index, target day index, and current user.
  Returns `{:ok, %Trip{}}` with refreshed preloads or `{:error, reason}`.
  The optional item types are `:destinations`, `:accommodations`, `:transfers`,
  `:activities`, and `:day_expenses`. All types move by default.

  ## Examples

      iex> move_trip_day(trip, 0, 2, user)
      {:ok, %Trip{}}
  """
  @spec move_trip_day(Trip.t(), integer(), integer(), User.t() | nil, :all | [atom()]) ::
          {:ok, Trip.t()} | {:error, term()}
  def move_trip_day(%Trip{} = trip, from_day_index, to_day_index, user, item_types \\ :all) do
    Trips.move_day(trip, from_day_index, to_day_index, user, item_types)
  end

  @doc """
  Saves the day orders for the given item types in one transaction.

  Each order lists the original day indices in their new order.
  """
  @spec reorder_trip_days(Trip.t(), %{atom() => [non_neg_integer()]}, User.t() | nil) ::
          {:ok, Trip.t()} | {:error, term()}
  def reorder_trip_days(%Trip{} = trip, orders, user) do
    Trips.reorder_days(trip, orders, user)
  end

  @doc """
  Stores a trip cover and updates the trip with the stored file metadata.

  Returns `{:ok, %Trip{}}` or `{:error, reason}`.
  """
  def update_trip_cover(%Trip{} = trip, %Plug.Upload{} = upload) do
    Trips.update_trip_cover(trip, upload)
  end

  @doc """
  Creates a tombstone snapshot and hard-deletes the trip and its associations.

  Pass the `%Trip{}` to remove.
  Returns `{:ok, %Trip{}}` or `{:error, reason}`.

  ## Examples

      iex> delete_trip(trip)
      {:ok, %Trip{}}
  """
  def delete_trip(%Trip{} = trip) do
    Trips.delete_trip(trip)
  end

  @doc """
  Restores a trip and its associations from a tombstone.

  Pass a `%TripTombstone{}` or tombstone id.
  Returns `{:ok, %Trip{}}` or `{:error, reason}` and generates a unique slug if needed.

  ## Examples

      iex> restore_trip_from_tombstone(tombstone)
      {:ok, %Trip{}}
  """
  def restore_trip_from_tombstone(tombstone_or_id) do
    Trips.restore_trip_from_tombstone(tombstone_or_id)
  end

  @doc """
  Builds a changeset for editing an existing trip.

  Pass the `%Trip{}` and optional attribute changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_trip(trip, %{"name" => "New"})
      %Ecto.Changeset{}
  """
  def change_trip(%Trip{} = trip, attrs \\ %{}) do
    Trips.change_trip(trip, attrs)
  end

  @doc """
  Adds a participant to the trip.

  Pass the `%Trip{}`, current actor `%User{}`, and participant user id.
  Returns `{:ok, %Trip{}}` with updated preloads or `{:error, reason}`.
  """
  def add_trip_participant(%Trip{} = trip, %User{} = actor, participant_id)
      when is_binary(participant_id) do
    Trips.add_trip_participant(trip, actor, participant_id)
  end

  @doc """
  Removes a participant from the trip.

  Pass the `%Trip{}`, current actor `%User{}`, and participant user id.
  Returns `{:ok, %Trip{}}` with updated preloads or `{:error, reason}`.
  """
  def remove_trip_participant(%Trip{} = trip, %User{} = actor, participant_id)
      when is_binary(participant_id) do
    Trips.remove_trip_participant(trip, actor, participant_id)
  end

  # Destinations functions
  @doc """
  Fetches a destination by id and raises if missing.

  Pass the destination id.
  Returns `%Destination{}` with its city preloaded.

  ## Examples

      iex> get_destination!(destination.id)
      %Destination{}
  """
  def get_destination!(id) do
    Destinations.get_destination!(id)
  end

  @doc """
  Lists destinations for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Destination{}` structs with cities preloaded.

  ## Examples

      iex> list_destinations(trip)
      [%Destination{}, ...]
  """
  def list_destinations(trip_or_id) do
    Destinations.list_destinations(trip_or_id)
  end

  @doc """
  Creates a destination for a trip.

  Pass the `%Trip{}` and destination attributes.
  Returns `{:ok, %Destination{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_destination(trip, %{"city_id" => city.id})
      {:ok, %Destination{}}
  """
  def create_destination(trip, attrs \\ %{}) do
    Destinations.create_destination(trip, attrs)
  end

  @doc """
  Updates a destination.

  Pass the `%Destination{}` and attribute changes.
  Returns `{:ok, %Destination{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_destination(destination, %{"end_day" => 2})
      {:ok, %Destination{}}
  """
  def update_destination(%Destination{} = destination, attrs) do
    Destinations.update_destination(destination, attrs)
  end

  @doc """
  Builds a changeset for a new destination with default day bounds.

  Pass the trip, the day index to anchor, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_destination(trip, 0)
      %Ecto.Changeset{}
  """
  def new_destination(trip, day_index, attrs \\ %{}) do
    Destinations.new_destination(trip, day_index, attrs)
  end

  @doc """
  Builds a changeset for editing a destination.

  Pass the `%Destination{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_destination(destination, %{"end_day" => 2})
      %Ecto.Changeset{}
  """
  def change_destination(%Destination{} = destination, attrs \\ %{}) do
    Destinations.change_destination(destination, attrs)
  end

  @doc """
  Deletes a destination.

  Pass the `%Destination{}` to remove.
  Returns `{:ok, %Destination{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_destination(destination)
      {:ok, %Destination{}}
  """
  def delete_destination(%Destination{} = destination) do
    Destinations.delete_destination(destination)
  end

  @doc """
  Filters items that span the given day index.

  Pass the day index and a list of items with `start_day` and `end_day` fields.
  Returns the items whose range includes the given day.

  ## Examples

      iex> items_for_day(0, destinations)
      [%Destination{}, ...]
  """
  def items_for_day(day_index, items) do
    Common.items_for_day(day_index, items)
  end

  # Expense functions

  @doc """
  Fetches an expense by id and raises if missing.

  Pass the expense id.
  Returns `%Expense{}`.

  ## Examples

      iex> get_expense!(expense.id)
      %Expense{}
  """
  def get_expense!(id) do
    Expenses.get_expense!(id)
  end

  @doc """
  Lists expenses for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Expense{}` structs ordered by newest first.

  ## Examples

      iex> list_expenses(trip)
      [%Expense{}, ...]
  """
  def list_expenses(trip_or_id) do
    Expenses.list_expenses(trip_or_id)
  end

  @doc """
  Creates a standalone expense for a trip.

  Pass the `%Trip{}` and expense attributes.
  Returns `{:ok, %Expense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_expense(trip, %{"name" => "Taxi"})
      {:ok, %Expense{}}
  """
  def create_expense(trip, attrs \\ %{}) do
    Expenses.create_expense(trip, attrs)
  end

  @doc """
  Updates an expense.

  Pass the `%Expense{}` and attribute changes.
  Returns `{:ok, %Expense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_expense(expense, %{"name" => "Taxi"})
      {:ok, %Expense{}}
  """
  def update_expense(%Expense{} = expense, attrs) do
    Expenses.update_expense(expense, attrs)
  end

  @doc """
  Builds a changeset for a new expense.

  Pass the `%Trip{}` and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_expense(trip)
      %Ecto.Changeset{}
  """
  def new_expense(trip, attrs \\ %{}) do
    Expenses.new_expense(trip, attrs)
  end

  @doc """
  Builds a changeset for editing an expense.

  Pass the `%Expense{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_expense(expense, %{"name" => "Taxi"})
      %Ecto.Changeset{}
  """
  def change_expense(%Expense{} = expense, attrs \\ %{}) do
    Expenses.change_expense(expense, attrs)
  end

  @doc """
  Deletes an expense.

  Pass the `%Expense{}` to remove.
  Returns `{:ok, %Expense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_expense(expense)
      {:ok, %Expense{}}
  """
  def delete_expense(%Expense{} = expense) do
    Expenses.delete_expense(expense)
  end

  @doc """
  Calculates the total budget for a trip by summing all expenses.

  If expenses are not preloaded, they will be fetched from the database.
  Each expense is converted to the trip's currency before summing.
  Returns a Money struct in the trip's currency.

  ## Examples

      iex> trip = %Trip{currency: "EUR", expenses: [%Expense{price: Money.new(:EUR, 1000)}]}
      iex> calculate_budget(trip)
      %Money{amount: 1000, currency: :EUR}
  """
  def calculate_budget(%Trip{} = trip) do
    Expenses.calculate_budget(trip)
  end

  @doc "Returns spending analytics and tab budgets for a fully loaded trip."
  @spec budget_report(Trip.t(), atom() | String.t()) :: map()
  def budget_report(%Trip{} = trip, currency), do: BudgetReport.build(trip, currency)

  # Budget category functions

  @doc """
  Fetches a budget category by id and raises if missing.

  Returns `%BudgetCategory{}` with estimate, actual expenses, food settings, and trip preloaded.
  """
  def get_budget_category!(id) do
    BudgetCategories.get_budget_category!(id)
  end

  @doc """
  Lists budget categories for a trip.

  Pass a `%Trip{}` or trip id.
  Returns Food first, followed by the remaining categories ordered by name,
  with estimate and actual expenses preloaded.
  """
  def list_budget_categories(trip_or_id) do
    BudgetCategories.list_budget_categories(trip_or_id)
  end

  @doc """
  Returns the actual total and fraction spent for a preloaded category below its plan.
  """
  @spec budget_category_spending_progress(BudgetCategory.t(), String.t()) ::
          {Money.t(), Decimal.t()} | nil
  def budget_category_spending_progress(%BudgetCategory{} = category, currency) do
    BudgetCategories.spending_progress(category, currency)
  end

  @doc """
  Returns the protected Food budget category for a trip.
  """
  def get_food_budget_category!(trip_or_id) do
    BudgetCategories.get_food_budget_category!(trip_or_id)
  end

  @doc """
  Creates a budget category and its estimated expense.

  Category estimates count toward the budget. Actual category expenses are separate
  expense rows and are excluded from the budget calculation.
  """
  def create_budget_category(%Trip{} = trip, attrs \\ %{}) do
    BudgetCategories.create_budget_category(trip, attrs)
  end

  @doc """
  Builds a changeset for a new budget category with a zero estimate.
  """
  def new_budget_category(%Trip{} = trip, attrs \\ %{}) do
    BudgetCategories.new_budget_category(trip, attrs)
  end

  @doc """
  Updates a budget category and resets automatic recalculation when its estimate changes.
  """
  def update_budget_category(%BudgetCategory{} = category, attrs) do
    BudgetCategories.update_budget_category(category, attrs)
  end

  @doc """
  Builds a changeset for editing a budget category.
  """
  def change_budget_category(%BudgetCategory{} = category, attrs \\ %{}) do
    BudgetCategories.change_budget_category(category, attrs)
  end

  @doc """
  Deletes a budget category and its category expenses.
  """
  def delete_budget_category(%BudgetCategory{} = category) do
    BudgetCategories.delete_budget_category(category)
  end

  @doc """
  Creates an actual expense for a budget category.

  Actual expenses are visible real spending records, but they do not count toward
  the budget while the estimated category expense is still active.
  """
  def create_budget_category_actual_expense(%BudgetCategory{} = category, attrs \\ %{}) do
    BudgetCategories.create_budget_category_actual_expense(category, attrs)
  end

  @doc """
  Updates an actual expense for a budget category.
  """
  def update_budget_category_actual_expense(%Expense{} = expense, attrs) do
    BudgetCategories.update_budget_category_actual_expense(expense, attrs)
  end

  @doc """
  Saves up to 100 actual expense cells atomically for a trip participant.

  Existing expenses require their expected original price. New expenses require only a price.
  A nil price deletes an existing expense.
  Pass `:expected_tail` to check the last expense ID before appending to the sheet.
  Returns the refreshed category or the zero-based index of a rejected cell and its error.
  """
  @spec save_actual_expense_cells(
          BudgetCategory.t(),
          User.t() | nil,
          [
            %{price: Money.t()}
            | %{id: pos_integer(), expected: Money.t(), price: Money.t() | nil}
          ],
          keyword()
        ) :: {:ok, BudgetCategory.t()} | {:error, term()}
  def save_actual_expense_cells(%BudgetCategory{} = category, user, cells, opts \\ []) do
    BudgetCategories.save_actual_expense_cells(category, user, cells, opts)
  end

  @doc """
  Deletes an actual expense for a budget category.
  """
  def delete_budget_category_actual_expense(%Expense{} = expense) do
    BudgetCategories.delete_budget_category_actual_expense(expense)
  end

  @doc """
  Replaces a category estimate with the sum of its actual expenses and keeps it in sync.
  """
  def recalculate_budget_category_estimate(%BudgetCategory{} = category) do
    BudgetCategories.recalculate_budget_category_estimate(category)
  end

  # Accommodation functions

  @doc """
  Fetches an accommodation by id and raises if missing.

  Pass the accommodation id.
  Returns `%Accommodation{}` with its expense preloaded.

  ## Examples

      iex> get_accommodation!(accommodation.id)
      %Accommodation{}
  """
  def get_accommodation!(id) do
    Accommodations.get_accommodation!(id)
  end

  @doc """
  Lists accommodations for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Accommodation{}` structs ordered by start day with expenses preloaded.

  ## Examples

      iex> list_accommodations(trip)
      [%Accommodation{}, ...]
  """
  def list_accommodations(trip_or_id) do
    Accommodations.list_accommodations(trip_or_id)
  end

  @doc """
  Creates an accommodation for a trip.

  Pass the `%Trip{}` and accommodation attributes, including nested expense attrs if present.
  Returns `{:ok, %Accommodation{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_accommodation(trip, %{"name" => "Hotel"})
      {:ok, %Accommodation{}}
  """
  def create_accommodation(trip, attrs \\ %{}) do
    Accommodations.create_accommodation(trip, attrs)
  end

  @doc """
  Updates an accommodation.

  Pass the `%Accommodation{}` and attribute changes.
  Returns `{:ok, %Accommodation{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_accommodation(accommodation, %{"name" => "Hotel"})
      {:ok, %Accommodation{}}
  """
  def update_accommodation(%Accommodation{} = accommodation, attrs) do
    Accommodations.update_accommodation(accommodation, attrs)
  end

  @doc """
  Builds a changeset for a new accommodation with default day bounds.

  Pass the trip, the day index to anchor, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_accommodation(trip, 0)
      %Ecto.Changeset{}
  """
  def new_accommodation(trip, day_index, attrs \\ %{}) do
    Accommodations.new_accommodation(trip, day_index, attrs)
  end

  @doc """
  Builds a changeset for editing an accommodation.

  Pass the `%Accommodation{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_accommodation(accommodation, %{"name" => "Hotel"})
      %Ecto.Changeset{}
  """
  def change_accommodation(%Accommodation{} = accommodation, attrs \\ %{}) do
    Accommodations.change_accommodation(accommodation, attrs)
  end

  @doc """
  Deletes an accommodation.

  Pass the `%Accommodation{}` to remove.
  Returns `{:ok, %Accommodation{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_accommodation(accommodation)
      {:ok, %Accommodation{}}
  """
  def delete_accommodation(%Accommodation{} = accommodation) do
    Accommodations.delete_accommodation(accommodation)
  end

  # Transfer functions

  @doc """
  Fetches a transfer by id and raises if missing.

  Pass the transfer id.
  Returns `%Transfer{}` with expense and cities preloaded.

  ## Examples

      iex> get_transfer!(transfer.id)
      %Transfer{}
  """
  def get_transfer!(id) do
    Transfers.get_transfer!(id)
  end

  @doc """
  Lists transfers for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Transfer{}` structs ordered by departure time with preloads.

  ## Examples

      iex> list_transfers(trip)
      [%Transfer{}, ...]
  """
  def list_transfers(trip_or_id) do
    Transfers.list_transfers(trip_or_id)
  end

  @doc """
  Creates a transfer for a trip.

  Pass the `%Trip{}` and transfer attributes, including nested expense attrs if present.
  Returns `{:ok, %Transfer{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_transfer(trip, %{"transport_mode" => "flight"})
      {:ok, %Transfer{}}
  """
  def create_transfer(trip, attrs \\ %{}) do
    Transfers.create_transfer(trip, attrs)
  end

  @doc """
  Updates a transfer.

  Pass the `%Transfer{}` and attribute changes.
  Returns `{:ok, %Transfer{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_transfer(transfer, %{"transport_mode" => "train"})
      {:ok, %Transfer{}}
  """
  def update_transfer(%Transfer{} = transfer, attrs) do
    Transfers.update_transfer(transfer, attrs)
  end

  @doc """
  Builds a changeset for a new transfer with defaults.

  Pass the trip, the day index, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_transfer(trip, 0)
      %Ecto.Changeset{}
  """
  def new_transfer(trip, day_index, attrs \\ %{}) do
    Transfers.new_transfer(trip, day_index, attrs)
  end

  @doc """
  Builds a changeset for editing a transfer.

  Pass the `%Transfer{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_transfer(transfer, %{"note" => "Terminal 1"})
      %Ecto.Changeset{}
  """
  def change_transfer(%Transfer{} = transfer, attrs \\ %{}) do
    Transfers.change_transfer(transfer, attrs)
  end

  @doc """
  Deletes a transfer.

  Pass the `%Transfer{}` to remove.
  Returns `{:ok, %Transfer{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_transfer(transfer)
      {:ok, %Transfer{}}
  """
  def delete_transfer(%Transfer{} = transfer) do
    Transfers.delete_transfer(transfer)
  end

  @doc """
  Moves a transfer to a new day after authorization and validation.

  Pass the `%Transfer{}`, new day index, trip, and current user.
  Returns `{:ok, %Transfer{}}` or `{:error, reason}`.

  ## Examples

      iex> move_transfer_to_day(transfer, 1, trip, user)
      {:ok, %Transfer{}}
  """
  def move_transfer_to_day(transfer, new_day_index, trip, user) do
    Transfers.move_transfer_to_day(transfer, new_day_index, trip, user)
  end

  @doc """
  Filters transfers for a day and sorts by departure time.

  Pass the day index and a list of transfers.
  Returns a list of `%Transfer{}`.

  ## Examples

      iex> transfers_for_day(0, transfers)
      [%Transfer{}, ...]
  """
  def transfers_for_day(day_index, transfers) do
    Transfers.transfers_for_day(day_index, transfers)
  end

  # Activity functions

  @doc """
  Fetches an activity by id and raises if missing.

  Pass the activity id.
  Returns `%Activity{}` with its expense preloaded.

  ## Examples

      iex> get_activity!(activity.id)
      %Activity{}
  """
  def get_activity!(id) do
    Activities.get_activity!(id)
  end

  @doc """
  Lists activities for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Activity{}` structs ordered by day and rank with expenses preloaded.

  ## Examples

      iex> list_activities(trip)
      [%Activity{}, ...]
  """
  def list_activities(trip_or_id) do
    Activities.list_activities(trip_or_id)
  end

  @doc """
  Creates an activity for a trip.

  Pass the `%Trip{}` and activity attributes, including nested expense attrs if present.
  Returns `{:ok, %Activity{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_activity(trip, %{"name" => "Museum"})
      {:ok, %Activity{}}
  """
  def create_activity(trip, attrs \\ %{}) do
    Activities.create_activity(trip, attrs)
  end

  @doc """
  Updates an activity.

  Pass the `%Activity{}` and attribute changes.
  Returns `{:ok, %Activity{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_activity(activity, %{"name" => "Museum"})
      {:ok, %Activity{}}
  """
  def update_activity(%Activity{} = activity, attrs) do
    Activities.update_activity(activity, attrs)
  end

  @doc """
  Builds a changeset for a new activity with defaults.

  Pass the trip, the day index, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_activity(trip, 0)
      %Ecto.Changeset{}
  """
  def new_activity(trip, day_index, attrs \\ %{}) do
    Activities.new_activity(trip, day_index, attrs)
  end

  @doc """
  Builds a changeset for editing an activity.

  Pass the `%Activity{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_activity(activity, %{"name" => "Museum"})
      %Ecto.Changeset{}
  """
  def change_activity(%Activity{} = activity, attrs \\ %{}) do
    Activities.change_activity(activity, attrs)
  end

  @doc """
  Deletes an activity.

  Pass the `%Activity{}` to remove.
  Returns `{:ok, %Activity{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_activity(activity)
      {:ok, %Activity{}}
  """
  def delete_activity(%Activity{} = activity) do
    Activities.delete_activity(activity)
  end

  @doc """
  Moves an activity to a new day after authorization and validation.

  Pass the `%Activity{}`, new day index, trip, user, and optional position.
  Returns `{:ok, %Activity{}}` or `{:error, reason}`.

  ## Examples

      iex> move_activity_to_day(activity, 1, trip, user)
      {:ok, %Activity{}}
  """
  def move_activity_to_day(activity, new_day_index, trip, user, position \\ :last) do
    Activities.move_activity_to_day(activity, new_day_index, trip, user, position)
  end

  @doc """
  Reorders an activity within its day after authorization and validation.

  Pass the `%Activity{}`, the new position, trip, and user.
  Returns `{:ok, %Activity{}}` or `{:error, reason}`.

  ## Examples

      iex> reorder_activity(activity, :first, trip, user)
      {:ok, %Activity{}}
  """
  def reorder_activity(activity, position, trip, user) do
    Activities.reorder_activity(activity, position, trip, user)
  end

  @doc """
  Filters activities for a day and sorts by rank.

  Pass the day index and a list of activities.
  Returns a list of `%Activity{}`.

  ## Examples

      iex> activities_for_day(0, activities)
      [%Activity{}, ...]
  """
  def activities_for_day(day_index, activities) do
    Activities.activities_for_day(day_index, activities)
  end

  # Notes functions

  @doc """
  Fetches a note by id and raises if missing.

  Pass the note id.
  Returns `%Note{}`.

  ## Examples

      iex> get_note!(note.id)
      %Note{}
  """
  def get_note!(id) do
    Notes.get_note!(id)
  end

  @doc """
  Lists notes for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%Note{}` structs ordered by rank.

  ## Examples

      iex> list_notes(trip)
      [%Note{}, ...]
  """
  def list_notes(trip_or_id) do
    Notes.list_notes(trip_or_id)
  end

  @doc """
  Creates a note for a trip.

  Pass the `%Trip{}` and note attributes.
  Returns `{:ok, %Note{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_note(trip, %{"title" => "Ideas"})
      {:ok, %Note{}}
  """
  def create_note(trip, attrs \\ %{}) do
    Notes.create_note(trip, attrs)
  end

  @doc """
  Updates a note.

  Pass the `%Note{}` and attribute changes.
  Returns `{:ok, %Note{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_note(note, %{"title" => "Ideas"})
      {:ok, %Note{}}
  """
  def update_note(%Note{} = note, attrs) do
    Notes.update_note(note, attrs)
  end

  @doc """
  Builds a changeset for a new note.

  Pass the trip, an optional day index, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_note(trip, %{"title" => "Ideas"})
      %Ecto.Changeset{}
  """
  def new_note(trip, attrs \\ %{}) do
    Notes.new_note(trip, attrs)
  end

  @doc """
  Builds a changeset for editing a note.

  Pass the `%Note{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_note(note, %{"title" => "Ideas"})
      %Ecto.Changeset{}
  """
  def change_note(%Note{} = note, attrs \\ %{}) do
    Notes.change_note(note, attrs)
  end

  @doc """
  Deletes a note.

  Pass the `%Note{}` to remove.
  Returns `{:ok, %Note{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_note(note)
      {:ok, %Note{}}
  """
  def delete_note(%Note{} = note) do
    Notes.delete_note(note)
  end

  @doc """
  Reorders a note within its trip after authorization and validation.

  Pass the `%Note{}`, the new position, trip, and user.
  Returns `{:ok, %Note{}}` or `{:error, reason}`.

  ## Examples

      iex> reorder_note(note, :first, trip, user)
      {:ok, %Note{}}
  """
  def reorder_note(note, position, trip, user) do
    Notes.reorder_note(note, position, trip, user)
  end

  # Day expense functions

  @doc """
  Fetches a day expense by id and raises if missing.

  Pass the day expense id.
  Returns `%DayExpense{}` with its expense preloaded.

  ## Examples

      iex> get_day_expense!(day_expense.id)
      %DayExpense{}
  """
  def get_day_expense!(id) do
    DayExpenses.get_day_expense!(id)
  end

  @doc """
  Lists day expenses for a trip.

  Pass a `%Trip{}` or trip id.
  Returns a list of `%DayExpense{}` structs ordered by day and rank with expenses preloaded.

  ## Examples

      iex> list_day_expenses(trip)
      [%DayExpense{}, ...]
  """
  def list_day_expenses(trip_or_id) do
    DayExpenses.list_day_expenses(trip_or_id)
  end

  @doc """
  Creates a day expense for a trip.

  Pass the `%Trip{}` and day expense attributes, including nested expense attrs if present.
  Returns `{:ok, %DayExpense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> create_day_expense(trip, %{"name" => "Snacks"})
      {:ok, %DayExpense{}}
  """
  def create_day_expense(trip, attrs \\ %{}) do
    DayExpenses.create_day_expense(trip, attrs)
  end

  @doc """
  Updates a day expense.

  Pass the `%DayExpense{}` and attribute changes.
  Returns `{:ok, %DayExpense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> update_day_expense(day_expense, %{"name" => "Snacks"})
      {:ok, %DayExpense{}}
  """
  def update_day_expense(%DayExpense{} = day_expense, attrs) do
    DayExpenses.update_day_expense(day_expense, attrs)
  end

  @doc """
  Builds a changeset for a new day expense with defaults.

  Pass the trip, the day index, and optional attributes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> new_day_expense(trip, 0)
      %Ecto.Changeset{}
  """
  def new_day_expense(trip, day_index, attrs \\ %{}) do
    DayExpenses.new_day_expense(trip, day_index, attrs)
  end

  @doc """
  Builds a changeset for editing a day expense.

  Pass the `%DayExpense{}` and optional changes.
  Returns `%Ecto.Changeset{}`.

  ## Examples

      iex> change_day_expense(day_expense, %{"name" => "Snacks"})
      %Ecto.Changeset{}
  """
  def change_day_expense(%DayExpense{} = day_expense, attrs \\ %{}) do
    DayExpenses.change_day_expense(day_expense, attrs)
  end

  @doc """
  Deletes a day expense.

  Pass the `%DayExpense{}` to remove.
  Returns `{:ok, %DayExpense{}}` or `{:error, %Ecto.Changeset{}}`.

  ## Examples

      iex> delete_day_expense(day_expense)
      {:ok, %DayExpense{}}
  """
  def delete_day_expense(%DayExpense{} = day_expense) do
    DayExpenses.delete_day_expense(day_expense)
  end

  @doc """
  Moves a day expense to a new day after authorization and validation.

  Pass the `%DayExpense{}`, new day index, trip, user, and optional position.
  Returns `{:ok, %DayExpense{}}` or `{:error, reason}`.

  ## Examples

      iex> move_day_expense_to_day(day_expense, 1, trip, user)
      {:ok, %DayExpense{}}
  """
  def move_day_expense_to_day(day_expense, new_day_index, trip, user, position \\ :last) do
    DayExpenses.move_day_expense_to_day(day_expense, new_day_index, trip, user, position)
  end

  @doc """
  Reorders a day expense within its day after authorization and validation.

  Pass the `%DayExpense{}`, the new position, trip, and user.
  Returns `{:ok, %DayExpense{}}` or `{:error, reason}`.

  ## Examples

      iex> reorder_day_expense(day_expense, :first, trip, user)
      {:ok, %DayExpense{}}
  """
  def reorder_day_expense(day_expense, position, trip, user) do
    DayExpenses.reorder_day_expense(day_expense, position, trip, user)
  end

  @doc """
  Filters day expenses for a day and sorts by rank.

  Pass the day index and a list of day expenses.
  Returns a list of `%DayExpense{}`.

  ## Examples

      iex> day_expenses_for_day(0, day_expenses)
      [%DayExpense{}, ...]
  """
  def day_expenses_for_day(day_index, day_expenses) do
    DayExpenses.day_expenses_for_day(day_index, day_expenses)
  end

  @spec search_trips(User.t() | nil, keyword()) :: [Trip.t()]
  defdelegate search_trips(user, opts \\ []), to: HamsterTravel.Planning.TripAccess, as: :search

  @spec get_visible_trip(User.t() | nil, term(), keyword()) :: Trip.t() | nil
  defdelegate get_visible_trip(user, id, opts \\ []),
    to: HamsterTravel.Planning.TripAccess,
    as: :get_visible

  @spec authorized?(atom(), Trip.t(), User.t() | nil) :: boolean()
  defdelegate authorized?(action, trip, user), to: HamsterTravel.Planning.Policy

  @spec participant?(Trip.t(), User.t() | nil) :: boolean()
  defdelegate participant?(trip, user), to: HamsterTravel.Planning.Policy

  @spec project_days(Trip.t()) :: map()
  defdelegate project_days(trip), to: HamsterTravel.Planning.DayProjection, as: :build

  @spec cover_present?(term()) :: boolean()
  defdelegate cover_present?(cover), to: HamsterTravel.Planning.TripCover, as: :present?

  @spec cover_url(term(), atom()) :: String.t() | nil
  defdelegate cover_url(file_and_scope, version), to: HamsterTravel.Planning.TripCover, as: :url

  @spec without_broadcasts((-> result)) :: result when result: term()
  defdelegate without_broadcasts(fun), to: HamsterTravel.Planning.PubSub

  @spec notify_journal_updated(Trip.t()) :: :ok
  def notify_journal_updated(trip) do
    Phoenix.PubSub.broadcast(
      HamsterTravel.PubSub,
      "journal:#{trip.id}",
      {[:journal, :updated], trip.id}
    )
  end

  @spec notify_trip_updated(Trip.t()) :: {:ok, Trip.t()}
  def notify_trip_updated(trip),
    do: HamsterTravel.Planning.PubSub.broadcast({:ok, trip}, [:trip, :updated], trip.id)

  @doc "Loads the associations needed to display an itinerary record after a change."
  @spec preload_itinerary_record(atom(), struct()) :: struct()
  defdelegate preload_itinerary_record(type, record), to: HamsterTravel.Planning.Trips

  @spec preload_trip_countries(Trip.t()) :: Trip.t()
  defdelegate preload_trip_countries(trip), to: HamsterTravel.Planning.Trips
end
