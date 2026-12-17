defmodule HamsterTravel.Repo.Migrations.BackfillLocations do
  use Ecto.Migration

  @fields ~w(address lat lon location_source location_provider_id location_attribution inserted_at updated_at)

  def up do
    schema = prefix() || "public"
    schema = String.replace(schema, "\"", "\"\"")

    for {table, owner} <- [{"activities", "activity_id"}, {"accommodations", "accommodation_id"}] do
      fields = Enum.join(@fields, ", ")
      present = @fields |> Enum.take(6) |> Enum.map_join(" OR ", &"#{&1} IS NOT NULL")

      execute("""
      INSERT INTO "#{schema}".locations (#{owner}, #{fields})
      SELECT id, #{fields} FROM "#{schema}".#{table} WHERE #{present}
      """)
    end
  end

  # Keep the copied data available until the locations table is rolled back.
  def down, do: :ok
end
