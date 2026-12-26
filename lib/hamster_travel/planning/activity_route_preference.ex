defmodule HamsterTravel.Planning.ActivityRoutePreference do
  @moduledoc false
  use Ecto.Schema
  import Ecto.Changeset

  schema "activity_route_preferences" do
    field :mode, :string
    belongs_to :trip, HamsterTravel.Planning.Trip, type: :binary_id
    belongs_to :from_activity, HamsterTravel.Planning.Activity
    belongs_to :to_activity, HamsterTravel.Planning.Activity
    timestamps()
  end

  def changeset(preference, attrs) do
    preference
    |> cast(attrs, [:trip_id, :from_activity_id, :to_activity_id, :mode])
    |> validate_required([:trip_id, :from_activity_id, :to_activity_id, :mode])
    |> validate_inclusion(:mode, ~w(walking driving))
    |> check_constraint(:to_activity_id, name: :different_route_endpoints)
    |> unique_constraint([:trip_id, :from_activity_id, :to_activity_id])
  end
end
