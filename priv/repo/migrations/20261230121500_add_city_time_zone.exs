defmodule HamsterTravel.Repo.Migrations.AddCityTimeZone do
  use Ecto.Migration

  def change do
    alter table(:cities) do
      add :time_zone, :string
    end
  end
end
