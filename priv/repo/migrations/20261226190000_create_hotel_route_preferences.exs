defmodule HamsterTravel.Repo.Migrations.CreateHotelRoutePreferences do
  use Ecto.Migration

  def change do
    create table(:hotel_route_preferences) do
      add :trip_id, references(:trips, type: :binary_id, on_delete: :delete_all), null: false
      add :accommodation_id, references(:accommodations, on_delete: :delete_all), null: false
      add :activity_id, references(:activities, on_delete: :delete_all), null: false
      add :direction, :string, null: false
      add :mode, :string, null: false
      timestamps()
    end

    create unique_index(
             :hotel_route_preferences,
             [:trip_id, :accommodation_id, :activity_id, :direction],
             name: :hotel_route_preferences_pair_index
           )

    create index(:hotel_route_preferences, [:accommodation_id])
    create index(:hotel_route_preferences, [:activity_id])

    create constraint(:hotel_route_preferences, :hotel_route_direction,
             check: "direction IN ('start', 'end')"
           )

    create constraint(:hotel_route_preferences, :hotel_route_mode,
             check: "mode IN ('walking', 'driving')"
           )
  end
end
