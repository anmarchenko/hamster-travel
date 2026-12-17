defmodule HamsterTravel.Repo.Migrations.CreateLocations do
  use Ecto.Migration

  def change do
    create table(:locations) do
      add :activity_id, references(:activities, on_delete: :delete_all)
      add :accommodation_id, references(:accommodations, on_delete: :delete_all)
      add :address, :text
      add :lat, :float
      add :lon, :float
      add :location_source, :string
      add :location_provider_id, :text
      add :location_attribution, :map
      timestamps()
    end

    create unique_index(:locations, [:activity_id])
    create unique_index(:locations, [:accommodation_id])

    create constraint(:locations, :location_owner,
             check: "num_nonnulls(activity_id, accommodation_id) = 1"
           )

    create constraint(:locations, :location_coordinate_pair,
             check: "(lat IS NULL) = (lon IS NULL)"
           )

    create constraint(:locations, :location_latitude_range,
             check: "lat IS NULL OR (lat >= -90 AND lat <= 90)"
           )

    create constraint(:locations, :location_longitude_range,
             check: "lon IS NULL OR (lon >= -180 AND lon <= 180)"
           )
  end
end
