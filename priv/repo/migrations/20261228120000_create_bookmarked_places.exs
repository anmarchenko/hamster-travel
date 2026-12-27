defmodule HamsterTravel.Repo.Migrations.CreateBookmarkedPlaces do
  use Ecto.Migration

  def up do
    create table(:bookmarked_places) do
      add :trip_id, references(:trips, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :description, :text
      timestamps()
    end

    create index(:bookmarked_places, [:trip_id])

    alter table(:locations) do
      add :bookmarked_place_id, references(:bookmarked_places, on_delete: :delete_all)
    end

    create unique_index(:locations, [:bookmarked_place_id])
    drop constraint(:locations, :location_owner)

    create constraint(:locations, :location_owner,
             check:
               "num_nonnulls(activity_id, accommodation_id, departure_transfer_id, arrival_transfer_id, bookmarked_place_id) = 1"
           )
  end

  def down do
    execute("DELETE FROM locations WHERE bookmarked_place_id IS NOT NULL")
    drop constraint(:locations, :location_owner)
    drop index(:locations, [:bookmarked_place_id])
    alter table(:locations), do: remove(:bookmarked_place_id)
    drop table(:bookmarked_places)

    create constraint(:locations, :location_owner,
             check:
               "num_nonnulls(activity_id, accommodation_id, departure_transfer_id, arrival_transfer_id) = 1"
           )
  end
end
