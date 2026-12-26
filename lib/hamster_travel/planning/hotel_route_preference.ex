defmodule HamsterTravel.Planning.HotelRoutePreference do
  @moduledoc false
  use Ecto.Schema
  import Ecto.Changeset

  schema "hotel_route_preferences" do
    field :direction, :string
    field :mode, :string
    belongs_to :trip, HamsterTravel.Planning.Trip, type: :binary_id
    belongs_to :accommodation, HamsterTravel.Planning.Accommodation
    belongs_to :activity, HamsterTravel.Planning.Activity
    timestamps()
  end

  def changeset(preference, attrs) do
    preference
    |> cast(attrs, [:trip_id, :accommodation_id, :activity_id, :direction, :mode])
    |> validate_required([:trip_id, :accommodation_id, :activity_id, :direction, :mode])
    |> validate_inclusion(:direction, ~w(start end))
    |> validate_inclusion(:mode, ~w(walking driving))
    |> unique_constraint([:trip_id, :accommodation_id, :activity_id, :direction],
      name: :hotel_route_preferences_pair_index
    )
  end
end
