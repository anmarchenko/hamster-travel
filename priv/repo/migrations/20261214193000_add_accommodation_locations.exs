defmodule HamsterTravel.Repo.Migrations.AddAccommodationLocations do
  use Ecto.Migration

  def change do
    alter table(:accommodations) do
      add :lat, :float
      add :lon, :float
      add :location_source, :string
      add :location_provider_id, :string
      add :location_attribution, :map
    end

    create constraint(:accommodations, :accommodation_coordinate_pair,
             check: "(lat IS NULL) = (lon IS NULL)"
           )

    create constraint(:accommodations, :accommodation_latitude_range,
             check: "lat IS NULL OR (lat >= -90 AND lat <= 90)"
           )

    create constraint(:accommodations, :accommodation_longitude_range,
             check: "lon IS NULL OR (lon >= -180 AND lon <= 180)"
           )
  end
end
