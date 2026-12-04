defmodule HamsterTravel.Mcp.Receipt do
  @moduledoc false
  use Ecto.Schema

  schema "mcp_receipts" do
    field :user_id, :binary_id
    field :request_id, :string
    field :fingerprint, :binary
    field :result, :map
    timestamps(updated_at: false)
  end
end
