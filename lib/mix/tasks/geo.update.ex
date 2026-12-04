defmodule Mix.Tasks.Geo.Update do
  @moduledoc "Refreshes GeoNames countries, regions, cities, and Russian translations."
  @shortdoc "Update GeoNames data without deleting existing records"
  use Mix.Task

  @impl Mix.Task
  def run([]) do
    Mix.Task.run("app.config")
    HamsterTravel.Release.update_geonames()
  end

  def run(_arguments), do: Mix.raise("usage: mix geo.update")
end
