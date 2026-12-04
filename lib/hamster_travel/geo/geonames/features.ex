defmodule HamsterTravel.Geo.Geonames.Features do
  alias HamsterTravel.Geo
  alias HamsterTravel.Geo.Country
  alias HamsterTravel.Geo.Geonames.{Client, FeaturesImporter, Translations}

  alias HamsterTravel.Repo

  def import(country_code) do
    with {:ok, features} <- Client.fetch_features_for_country(country_code),
         {:ok, translations} <- Translations.fetch(country_code) do
      Repo.transaction(fn ->
        {:ok, counts} = FeaturesImporter.process(features, country_code, translations)
        country = Geo.find_country_by_iso(country_code)
        update_country_translation(country, Map.get(translations, country.geonames_id))
        counts
      end)
    end
  end

  defp update_country_translation(_, nil), do: nil

  defp update_country_translation(country, name_ru) do
    changeset = Country.changeset(country, %{name_ru: name_ru})
    Repo.update!(changeset)
  end
end
