defmodule HamsterTravel.Geo.Geonames do
  @moduledoc """
  Handles downloading, parsing, and importing geonames data.
  """
  alias HamsterTravel.Geo.{City, Country, Region}
  alias HamsterTravel.Geo.Geonames.{Countries, Features}
  alias HamsterTravel.Repo

  require Logger

  @lock_key 7_142_601

  @doc "Refreshes GeoNames without deleting records. Only one import can run per database."
  @spec import() :: {:ok, map()} | {:error, term()}
  def import do
    Repo.checkout(
      fn ->
        case Repo.query!("SELECT pg_try_advisory_lock($1)", [@lock_key]).rows do
          [[true]] ->
            try do
              import_all()
            after
              Repo.query!("SELECT pg_advisory_unlock($1)", [@lock_key])
            end

          [[false]] ->
            {:error, :already_running}
        end
      end,
      timeout: :infinity
    )
  end

  defp import_all do
    before_counts = counts()
    Logger.info("Starting GeoNames update; before=#{inspect(before_counts)}")

    with {:ok, countries} <- Countries.import(),
         :ok <- import_features(Enum.sort(countries.country_codes)) do
      after_counts = counts()
      summary = %{before: before_counts, after: after_counts}
      Logger.info("GeoNames update complete (no deletions); #{inspect(summary)}")
      {:ok, summary}
    end
  end

  defp import_features(country_codes) do
    Enum.reduce_while(country_codes, :ok, fn country_code, :ok ->
      case Features.import(country_code) do
        {:ok, _counts} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {country_code, reason}}}
      end
    end)
  end

  defp counts do
    %{
      countries: Repo.aggregate(Country, :count),
      regions: Repo.aggregate(Region, :count),
      cities: Repo.aggregate(City, :count)
    }
  end
end
