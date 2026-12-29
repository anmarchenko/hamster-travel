defmodule HamsterTravel.Repo.Migrations.CreateTripPhotos do
  use Ecto.Migration

  def change do
    create table(:trip_photos, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :storage_key, :uuid, null: false
      add :file, :string, null: false
      add :trip_id, references(:trips, type: :uuid, on_delete: :delete_all), null: false
      add :activity_id, references(:activities, on_delete: :delete_all)
      add :transfer_id, references(:transfers, on_delete: :delete_all)
      add :accommodation_id, references(:accommodations, on_delete: :delete_all)
      timestamps(type: :utc_datetime_usec)
    end

    create index(:trip_photos, [:trip_id])
    create index(:trip_photos, [:activity_id])
    create index(:trip_photos, [:transfer_id])
    create index(:trip_photos, [:accommodation_id])

    create constraint(:trip_photos, :one_photo_entity,
             check: "num_nonnulls(activity_id, transfer_id, accommodation_id) = 1"
           )
  end
end
