defmodule HamsterTravel.Repo.Migrations.CreateActivityRoutePreferences do
  use Ecto.Migration

  def change do
    create table(:activity_route_preferences) do
      add :trip_id, references(:trips, type: :binary_id, on_delete: :delete_all), null: false
      add :from_activity_id, references(:activities, on_delete: :delete_all), null: false
      add :to_activity_id, references(:activities, on_delete: :delete_all), null: false
      add :mode, :string, null: false
      timestamps()
    end

    create unique_index(:activity_route_preferences, [
             :trip_id,
             :from_activity_id,
             :to_activity_id
           ])

    create index(:activity_route_preferences, [:from_activity_id])
    create index(:activity_route_preferences, [:to_activity_id])

    create constraint(:activity_route_preferences, :different_route_endpoints,
             check: "from_activity_id <> to_activity_id"
           )

    create constraint(:activity_route_preferences, :valid_route_mode,
             check: "mode IN ('walking', 'driving')"
           )
  end
end
