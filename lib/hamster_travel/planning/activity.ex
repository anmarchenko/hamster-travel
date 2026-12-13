defmodule HamsterTravel.Planning.Activity do
  use Ecto.Schema
  import Ecto.Changeset
  import HamsterTravel.Utilities.EctoOrdered

  alias HamsterTravel.Planning.Common

  schema "activities" do
    field :name, :string
    field :day_index, :integer
    field :priority, :integer
    field :link, :string
    field :address, :string
    field :description, :string
    field :lat, :float
    field :lon, :float
    field :location_source, Ecto.Enum, values: [:manual, :geoapify_place, :geoapify_address]
    field :location_provider_id, :string
    field :location_attribution, :map
    field :rank, :integer
    field :position, :any, virtual: true

    belongs_to(:trip, HamsterTravel.Planning.Trip, type: :binary_id)
    has_one(:expense, HamsterTravel.Planning.Expense)

    timestamps()
  end

  @doc false
  def changeset(activity, attrs) do
    activity
    |> cast(attrs, [
      :name,
      :day_index,
      :priority,
      :link,
      :address,
      :description,
      :lat,
      :lon,
      :location_source,
      :location_provider_id,
      :location_attribution,
      :trip_id,
      :position
    ])
    |> invalidate_changed_address()
    |> validate_location()
    |> Common.cast_expense()
    |> validate_required([:name, :day_index, :priority, :trip_id])
    |> validate_number(:day_index, greater_than_or_equal_to: 0)
    |> validate_inclusion(:priority, 1..3)
    |> set_order(:position, :rank, [:trip_id, :day_index])
  end

  defp invalidate_changed_address(changeset) do
    confirmed? =
      Enum.all?(["lat", "lon"], fn key ->
        Map.has_key?(changeset.params, key) && changeset.params[key] not in [nil, ""]
      end)

    if changed?(changeset, :address) && !confirmed? do
      changeset
      |> put_change(:lat, nil)
      |> put_change(:lon, nil)
      |> put_change(:location_source, nil)
      |> put_change(:location_provider_id, nil)
    else
      changeset
    end
  end

  defp validate_location(changeset) do
    changeset =
      changeset
      |> validate_number(:lat, greater_than_or_equal_to: -90, less_than_or_equal_to: 90)
      |> validate_number(:lon, greater_than_or_equal_to: -180, less_than_or_equal_to: 180)
      |> check_constraint(:lat, name: :activity_coordinate_pair)
      |> check_constraint(:lat, name: :activity_latitude_range)
      |> check_constraint(:lon, name: :activity_longitude_range)

    case {get_field(changeset, :lat), get_field(changeset, :lon)} do
      {nil, nil} -> changeset
      {nil, _} -> add_error(changeset, :lat, "must be provided with longitude")
      {_, nil} -> add_error(changeset, :lon, "must be provided with latitude")
      {_, _} -> validate_required(changeset, [:location_source])
    end
  end
end
