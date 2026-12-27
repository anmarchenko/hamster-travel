defmodule HamsterTravel.Planning.BookmarkedPlace do
  @moduledoc "A trip-wide saved place with optional location data."
  use Ecto.Schema
  import Ecto.Changeset

  alias HamsterTravel.Planning.{Location, Trip}

  schema "bookmarked_places" do
    field :name, :string
    field :description, :string
    has_one :location, Location, on_replace: :delete
    belongs_to :trip, Trip, type: :binary_id
    timestamps()
  end

  @type t :: %__MODULE__{}

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(place, attrs) do
    place
    |> cast(attrs, [:name, :description])
    |> Location.cast_location()
    |> validate_required([:name, :trip_id])
    |> validate_length(:name, max: 256)
    |> validate_length(:description, max: 10_000)
    |> foreign_key_constraint(:trip_id)
  end
end
