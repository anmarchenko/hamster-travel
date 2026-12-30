defmodule HamsterTravel.Geo.Gdp do
  @moduledoc """
  Nominal GDP per person at current US dollar prices for one calendar year.
  See scripts/atlas_gdp.exs for sources. Rank in cents before rounding for display.
  """

  alias HamsterTravel.Geo.Country

  path = Path.expand("../../../priv/atlas/gdp_per_capita_usd_cents.json", __DIR__)
  @external_resource path
  snapshot = path |> File.read!() |> Jason.decode!()
  year = Map.fetch!(snapshot, "year")

  entries =
    for source <- [:un, :world_bank, :imf],
        {iso, cents} <- Map.get(snapshot, Atom.to_string(source), %{}) do
      {iso, %{cents: cents, usd: div(cents + 50, 100), source: source, year: year}}
    end

  @profiles Map.new(entries)
  if map_size(@profiles) != length(entries), do: raise("Duplicate GDP per capita entries")

  @type t :: %{
          cents: pos_integer(),
          usd: pos_integer(),
          source: :un | :world_bank | :imf,
          year: pos_integer()
        }

  @spec cents(Country.t()) :: pos_integer() | nil
  def cents(country), do: for_country(country)[:cents]

  @spec for_country(Country.t()) :: t() | nil
  def for_country(%Country{iso: iso}), do: @profiles[iso]
end
