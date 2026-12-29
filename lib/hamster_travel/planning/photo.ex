defmodule HamsterTravel.Planning.Photo do
  use Ecto.Schema
  use Waffle.Ecto.Schema

  alias HamsterTravel.Planning.PhotoFile

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "trip_photos" do
    field :storage_key, Ecto.UUID
    field :file, PhotoFile.Type
    belongs_to :trip, HamsterTravel.Planning.Trip, type: :binary_id
    belongs_to :activity, HamsterTravel.Planning.Activity
    belongs_to :transfer, HamsterTravel.Planning.Transfer
    belongs_to :accommodation, HamsterTravel.Planning.Accommodation
    timestamps(type: :utc_datetime_usec)
  end

  @type t :: %__MODULE__{}
end
