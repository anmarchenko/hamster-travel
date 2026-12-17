defmodule HamsterTravel.Planning.LocationMigrationTest do
  use ExUnit.Case, async: false

  alias HamsterTravel.Repo

  @migrations [
    {20_261_215_120_000, HamsterTravel.Repo.Migrations.CreateLocations, "create_locations"},
    {20_261_215_120_100, HamsterTravel.Repo.Migrations.BackfillLocations, "backfill_locations"},
    {20_261_215_120_200, HamsterTravel.Repo.Migrations.RemoveLegacyLocationColumns,
     "remove_legacy_location_columns"}
  ]
  @fields ~w(address lat lon location_source location_provider_id location_attribution inserted_at updated_at)

  test "create, backfill, and removal preserve existing data and support rollback" do
    for {version, module, filename} <- @migrations do
      unless Code.ensure_loaded?(module),
        do: Code.require_file("priv/repo/migrations/#{version}_#{filename}.exs")
    end

    {:ok, migration_repo} =
      Repo.start_link(name: nil, pool: DBConnection.ConnectionPool, pool_size: 2)

    previous_repo = Repo.put_dynamic_repo(migration_repo)

    try do
      schema = "location_migration_#{System.unique_integer([:positive])}"
      Repo.query!(~s(CREATE SCHEMA "#{schema}"))

      try do
        create_legacy_data(schema)
        before = legacy_rows(schema)
        unchanged = other_fields(schema)
        migrate(schema, Enum.at(@migrations, 0), :up)
        assert legacy_rows(schema) == before
        assert Repo.query!(~s|SELECT count(*) FROM "#{schema}".locations|).rows == [[0]]

        migrate(schema, Enum.at(@migrations, 1), :up)
        assert_locations(schema, before)
        assert legacy_rows(schema) == before

        migrate(schema, Enum.at(@migrations, 2), :up)
        assert_locations(schema, before)
        assert other_fields(schema) == unchanged

        assert Repo.query!(
                 """
                 SELECT count(*) FROM information_schema.columns
                 WHERE table_schema = $1 AND table_name IN ('activities', 'accommodations')
                   AND column_name = ANY($2)
                 """,
                 [schema, Enum.take(@fields, 6)]
               ).rows == [[0]]

        for migration <- Enum.reverse(@migrations), do: migrate(schema, migration, :down)
        assert legacy_rows(schema) == before
        assert other_fields(schema) == unchanged
      after
        Repo.query!(~s(DROP SCHEMA "#{schema}" CASCADE))
      end
    after
      Repo.put_dynamic_repo(previous_repo)
      Supervisor.stop(migration_repo)
    end
  end

  defp migrate(schema, {version, module, _}, direction) do
    assert :ok ==
             apply(Ecto.Migrator, direction, [Repo, version, module, [prefix: schema, log: false]])
  end

  defp create_legacy_data(schema) do
    snapshots = [
      [
        "日本橋 2-11-2",
        35.68,
        139.77,
        "geoapify_place",
        "provider-123",
        %{"license" => "ODbL", "nested" => [1, "текст"]}
      ],
      ["Париж\nRue de Rivoli", nil, nil, nil, nil, nil],
      [nil, 0.0, 0.0, "manual", nil, nil],
      [nil, nil, nil, nil, nil, nil],
      [nil, nil, nil, nil, nil, %{"legacy" => true}],
      ["", nil, nil, nil, nil, %{}]
    ]

    for table <- ~w(activities accommodations) do
      Repo.query!("""
      CREATE TABLE "#{schema}".#{table} (
        id bigserial PRIMARY KEY, name text, note text, link text, trip_id uuid,
        address text, lat double precision, lon double precision,
        location_source text, location_provider_id text, location_attribution jsonb,
        inserted_at timestamp(0) NOT NULL, updated_at timestamp(0) NOT NULL
      )
      """)

      for {snapshot, index} <- Enum.with_index(snapshots, 1) do
        Repo.query!(
          """
          INSERT INTO "#{schema}".#{table}
            (id, name, note, link, trip_id, #{Enum.join(@fields, ", ")})
          VALUES ($1, $2, 'Keep my booking notes', 'https://booking.example.com/', $3,
                  $4, $5, $6, $7, $8, $9, $10, $11)
          """,
          [index, "#{table} #{index}", Ecto.UUID.bingenerate()] ++
            snapshot ++
            [~N[2023-06-12 08:00:00], ~N[2026-12-14 17:30:00]]
        )
      end
    end
  end

  defp legacy_rows(schema) do
    Map.new(~w(activities accommodations), fn table ->
      {table,
       Repo.query!(
         ~s(SELECT id, #{Enum.join(@fields, ", ")} FROM "#{schema}".#{table} ORDER BY id)
       ).rows}
    end)
  end

  defp other_fields(schema) do
    Map.new(~w(activities accommodations), fn table ->
      {table,
       Repo.query!(~s(SELECT id, name, note, link, trip_id FROM "#{schema}".#{table} ORDER BY id)).rows}
    end)
  end

  defp assert_locations(schema, before) do
    for {table, owner} <- [{"activities", "activity_id"}, {"accommodations", "accommodation_id"}] do
      expected =
        Enum.filter(before[table], fn row -> Enum.any?(Enum.slice(row, 1, 6), &(!is_nil(&1))) end)

      assert Repo.query!(
               ~s(SELECT #{owner}, #{Enum.join(@fields, ", ")} FROM "#{schema}".locations WHERE #{owner} IS NOT NULL ORDER BY #{owner})
             ).rows == expected
    end
  end
end
