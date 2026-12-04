defmodule HamsterTravel.Geo.Geonames.Countries do
  alias HamsterTravel.Geo.Geonames.{Client, CountriesImporter}

  def import do
    case Client.fetch_countries() do
      {:ok, countries} ->
        CountriesImporter.process(countries)

      {:error, _reason} = error ->
        error
    end
  end
end
