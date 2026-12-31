defmodule HamsterTravel.Repo.Migrations.CreateJournalEntries do
  use Ecto.Migration

  def change do
    create table(:journal_entries) do
      add :trip_id, references(:trips, type: :uuid, on_delete: :delete_all), null: false
      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
      add :day_index, :integer, null: false
      add :body, :text, null: false
      timestamps()
    end

    create unique_index(:journal_entries, [:trip_id, :user_id, :day_index])
    create index(:journal_entries, [:user_id])
  end
end
