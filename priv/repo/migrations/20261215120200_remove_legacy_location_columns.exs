defmodule HamsterTravel.Repo.Migrations.RemoveLegacyLocationColumns do
  use Ecto.Migration

  @fields ~w(address lat lon location_source location_provider_id location_attribution)

  def up do
    for table <- [:activities, :accommodations] do
      alter table(table) do
        remove :address, :text
        remove :lat, :float
        remove :lon, :float
        remove :location_source, :string
        remove :location_provider_id, :string
        remove :location_attribution, :map
      end
    end
  end

  def down do
    for table <- [:activities, :accommodations] do
      alter table(table) do
        add :address, :text
        add :lat, :float
        add :lon, :float
        add :location_source, :string
        add :location_provider_id, :string
        add :location_attribution, :map
      end
    end

    flush()

    schema = prefix() || "public"
    schema = String.replace(schema, "\"", "\"\"")

    for {table, owner, prefix} <- [
          {"activities", "activity_id", "activity"},
          {"accommodations", "accommodation_id", "accommodation"}
        ] do
      restored = @fields |> Enum.map_join(", ", &"#{&1} = l.#{&1}")

      execute(
        ~s(UPDATE "#{schema}".#{table} p SET #{restored} FROM "#{schema}".locations l WHERE l.#{owner} = p.id)
      )

      create constraint(String.to_atom(table), String.to_atom("#{prefix}_coordinate_pair"),
               check: "(lat IS NULL) = (lon IS NULL)"
             )

      create constraint(String.to_atom(table), String.to_atom("#{prefix}_latitude_range"),
               check: "lat IS NULL OR (lat >= -90 AND lat <= 90)"
             )

      create constraint(String.to_atom(table), String.to_atom("#{prefix}_longitude_range"),
               check: "lon IS NULL OR (lon >= -180 AND lon <= 180)"
             )
    end
  end
end
