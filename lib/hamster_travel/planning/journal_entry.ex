defmodule HamsterTravel.Planning.JournalEntry do
  @moduledoc false
  use Ecto.Schema

  schema "journal_entries" do
    belongs_to :trip, HamsterTravel.Planning.Trip, type: :binary_id
    belongs_to :user, HamsterTravel.Accounts.User, type: :binary_id
    field :day_index, :integer
    field :body, :string, redact: true
    timestamps()
  end
end
