defmodule HamsterTravel.Repo.Migrations.AddTransferLocations do
  use Ecto.Migration

  def up do
    alter table(:locations) do
      add :departure_transfer_id, references(:transfers, on_delete: :delete_all)
      add :arrival_transfer_id, references(:transfers, on_delete: :delete_all)
    end

    create unique_index(:locations, [:departure_transfer_id])
    create unique_index(:locations, [:arrival_transfer_id])
    drop constraint(:locations, :location_owner)

    create constraint(:locations, :location_owner,
             check:
               "num_nonnulls(activity_id, accommodation_id, departure_transfer_id, arrival_transfer_id) = 1"
           )
  end

  def down do
    execute(
      "DELETE FROM locations WHERE departure_transfer_id IS NOT NULL OR arrival_transfer_id IS NOT NULL"
    )

    drop constraint(:locations, :location_owner)
    drop index(:locations, [:departure_transfer_id])
    drop index(:locations, [:arrival_transfer_id])

    alter table(:locations) do
      remove :departure_transfer_id
      remove :arrival_transfer_id
    end

    create constraint(:locations, :location_owner,
             check: "num_nonnulls(activity_id, accommodation_id) = 1"
           )
  end
end
