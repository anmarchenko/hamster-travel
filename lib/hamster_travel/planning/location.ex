defmodule HamsterTravel.Planning.Location do
  @moduledoc "Owned itinerary locations with optional coordinates and shared validation."
  use Ecto.Schema
  import Ecto.Changeset

  @fields ~w(address lat lon location_source location_provider_id location_attribution)a
  @point_fields @fields -- [:address]

  @spec fields() :: [atom()]
  def fields, do: @fields

  schema "locations" do
    field :address, :string
    field :lat, :float
    field :lon, :float
    field :location_source, Ecto.Enum, values: [:manual, :geoapify_place, :geoapify_address]
    field :location_provider_id, :string
    field :location_attribution, :map
    belongs_to :activity, HamsterTravel.Planning.Activity
    belongs_to :departure_transfer, HamsterTravel.Planning.Transfer
    belongs_to :arrival_transfer, HamsterTravel.Planning.Transfer
    belongs_to :accommodation, HamsterTravel.Planning.Accommodation
    belongs_to :bookmarked_place, HamsterTravel.Planning.BookmarkedPlace
    timestamps()
  end

  @type t :: %__MODULE__{}

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(location, attrs) do
    location
    |> cast(attrs, @fields)
    |> invalidate_changed_address()
    |> validate_point()
    |> check_constraint(:lat, name: :location_coordinate_pair)
    |> check_constraint(:lat, name: :location_latitude_range)
    |> check_constraint(:lon, name: :location_longitude_range)
    |> check_constraint(:activity_id, name: :location_owner)
    |> unique_constraint(:activity_id)
    |> unique_constraint(:accommodation_id)
    |> unique_constraint(:departure_transfer_id)
    |> unique_constraint(:arrival_transfer_id)
    |> unique_constraint(:bookmarked_place_id)
  end

  @doc "Casts an optional owned location from nested parent parameters."
  @spec cast_location(Ecto.Changeset.t(), atom()) :: Ecto.Changeset.t()
  def cast_location(parent, association \\ :location) do
    case Map.fetch(parent.params || %{}, Atom.to_string(association)) do
      :error ->
        parent

      {:ok, nil} ->
        put_assoc(parent, association, nil)

      {:ok, attrs} when is_map(attrs) ->
        put_location(parent, association, attrs)

      _ ->
        add_error(parent, association, "is invalid")
    end
  end

  defp put_location(parent, association, attrs) do
    existing = get_field(parent, association)
    location = changeset(existing || %__MODULE__{}, attrs)

    if location.valid? && Enum.all?(@fields, &is_nil(get_field(location, &1))) do
      if existing, do: put_assoc(parent, association, nil), else: parent
    else
      put_assoc(parent, association, location)
    end
  end

  defp validate_point(changeset) do
    changeset
    |> validate_number(:lat, greater_than_or_equal_to: -90, less_than_or_equal_to: 90)
    |> validate_number(:lon, greater_than_or_equal_to: -180, less_than_or_equal_to: 180)
    |> validate_pair()
  end

  @doc "Creates an independent location for a copied itinerary record."
  @spec copy(t() | nil) :: t() | nil
  def copy(nil), do: nil
  def copy(%__MODULE__{} = location), do: struct(__MODULE__, Map.take(location, @fields))

  defp invalidate_changed_address(changeset) do
    confirmed? = Enum.all?(~w(lat lon), &(changeset.params[&1] not in [nil, ""]))

    cond do
      changed?(changeset, :address) && !confirmed? ->
        cleared = clear(changeset)

        if Enum.any?(~w(lat lon), &(changeset.params[&1] not in [nil, ""])),
          do: add_error(cleared, :lat, "must be provided with longitude"),
          else: cleared

      cleared_coordinates?(changeset.params) ->
        clear(changeset)

      confirmed? ->
        manual_source_if_moved(changeset)

      true ->
        changeset
    end
  end

  defp cleared_coordinates?(params) do
    Enum.all?(~w(lat lon), &(Map.has_key?(params, &1) && params[&1] in [nil, ""]))
  end

  defp manual_source_if_moved(changeset) do
    if (changed?(changeset, :lat) || changed?(changeset, :lon)) &&
         !Map.has_key?(changeset.params, "location_source") do
      changeset
      |> put_change(:location_source, :manual)
      |> put_change(:location_provider_id, nil)
      |> put_change(:location_attribution, nil)
    else
      changeset
    end
  end

  defp clear(changeset), do: Enum.reduce(@point_fields, changeset, &put_change(&2, &1, nil))

  defp validate_pair(changeset) do
    case {get_field(changeset, :lat), get_field(changeset, :lon)} do
      {nil, nil} -> changeset
      {nil, _} -> add_error(changeset, :lat, "must be provided with longitude")
      {_, nil} -> add_error(changeset, :lon, "must be provided with latitude")
      {_, _} -> validate_required(changeset, [:location_source])
    end
  end

  @spec context(map(), non_neg_integer(), non_neg_integer() | nil) ::
          {tuple() | nil, [String.t()], String.t() | nil}
  def context(trip, first, last \\ nil)

  def context(%{destinations: destinations}, first, last) when is_list(destinations) do
    first = day(first)
    last = day(last || first)
    current = Enum.filter(destinations, &(&1.start_day <= last && &1.end_day >= first))
    scope = if current == [], do: destinations, else: current

    cities =
      scope
      |> Enum.flat_map(fn
        %{city: %{lat: lat, lon: lon, country_code: country, name: name}} ->
          [{lat, lon, country, name}]

        _ ->
          []
      end)
      |> Enum.uniq()

    countries = cities |> Enum.map(&elem(&1, 2)) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    case cities do
      [{lat, lon, _, name}] -> {{lat, lon}, countries, name}
      _ -> {nil, countries, nil}
    end
  end

  def context(_, _, _), do: {nil, [], nil}
  defp day(value) when is_integer(value), do: value

  defp day(value) when is_binary(value) do
    case Integer.parse(value) do
      {day, ""} -> day
      _ -> 0
    end
  end

  defp day(_), do: 0
end
