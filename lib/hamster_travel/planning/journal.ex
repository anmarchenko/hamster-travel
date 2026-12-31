defmodule HamsterTravel.Planning.Journal do
  @moduledoc "The shared, editable contents of one finished trip's journal."
  use Ecto.Schema

  @primary_key {:trip_id, :binary_id, autogenerate: false}
  schema "journals" do
    field :document, :map, default: %{}
    field :illustrations, :map, default: %{}
    timestamps()
  end

  @type t :: %__MODULE__{}
end
