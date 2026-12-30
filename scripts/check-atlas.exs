# Run from the repository root with mix run --no-start scripts/check-atlas.exs REPORT.jsonl
Code.require_file("atlas_audit.exs", __DIR__)
Code.require_file("atlas_gdp.exs", __DIR__)
Code.require_file("atlas_review.exs", __DIR__)

{path, previous} =
  case System.argv() do
    [path] ->
      {path, nil}

    [path, "--previous", previous] ->
      {path, AtlasReview.previous(previous)}

    _ ->
      Mix.raise(
        "Usage: mix run --no-start scripts/check-atlas.exs REPORT.jsonl [--previous LAST.all.jsonl]"
      )
  end

for suffix <- ["", ".all.jsonl", ".gdp.json"], File.exists?(path <> suffix) do
  Mix.raise("Choose a fresh report path. #{path <> suffix} already exists.")
end

for app <- [:req, :localize, :tz] do
  {:ok, _} = Application.ensure_all_started(app)
end

rows = AtlasAudit.fetch() |> AtlasAudit.report()

# The automation can run these helpers by absolute path in a checkout predating GDP.
gdp =
  if File.exists?("lib/hamster_travel/geo/gdp.ex") or
       File.exists?("priv/atlas/gdp_per_capita_usd_cents.json") do
    AtlasGDP.fetch() |> AtlasGDP.review(path <> ".gdp.json")
  else
    IO.puts(:stderr, "GDP unavailable in this checkout. Auditing the other atlas fields.")
    []
  end

if gdp != [], do: IO.puts(:stderr, "GDP per capita candidate written to #{path}.gdp.json")
AtlasReview.write(path, AtlasReview.review(gdp ++ rows, previous))
