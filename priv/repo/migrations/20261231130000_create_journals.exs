defmodule HamsterTravel.Repo.Migrations.CreateJournals do
  use Ecto.Migration

  def change do
    create table(:journals, primary_key: false) do
      add :trip_id, references(:trips, type: :uuid, on_delete: :delete_all), primary_key: true
      add :document, :map, null: false, default: %{}
      add :illustrations, :map, null: false, default: %{}
      timestamps()
    end
  end
end
