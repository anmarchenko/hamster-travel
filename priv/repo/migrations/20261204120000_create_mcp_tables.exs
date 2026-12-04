defmodule HamsterTravel.Repo.Migrations.CreateMcpTables do
  use Ecto.Migration

  def change do
    create table(:mcp_credentials, primary_key: false) do
      add :token_hash, :binary, primary_key: true
      add :kind, :string, null: false
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :client_id, :string, null: false
      add :resource, :string, null: false
      add :scope, :string, null: false
      add :redirect_uri, :string
      add :challenge, :string
      add :family_id, :uuid, null: false
      add :expires_at, :utc_datetime, null: false
    end

    create index(:mcp_credentials, [:family_id])
    create index(:mcp_credentials, [:expires_at])

    create table(:mcp_receipts) do
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :request_id, :string, null: false
      add :fingerprint, :binary, null: false
      add :result, :map, null: false
      timestamps(updated_at: false)
    end

    create unique_index(:mcp_receipts, [:user_id, :request_id])
  end
end
