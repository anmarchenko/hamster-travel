defmodule HamsterTravel.Mcp.Credential do
  @moduledoc false
  use Ecto.Schema

  @primary_key {:token_hash, :binary, autogenerate: false}
  schema "mcp_credentials" do
    field :kind, :string
    field :user_id, :binary_id
    field :client_id, :string
    field :resource, :string
    field :scope, :string
    field :redirect_uri, :string
    field :challenge, :string
    field :family_id, Ecto.UUID
    field :expires_at, :utc_datetime
  end
end
