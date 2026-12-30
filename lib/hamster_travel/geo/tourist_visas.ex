defmodule HamsterTravel.Geo.TouristVisas do
  @moduledoc """
  Short tourist trips on ordinary passports. Review each passport separately
  against the sources in docs/atlas-maintenance.md before advancing its date.
  """

  path = Path.expand("../../../priv/atlas/visas.json", __DIR__)
  @external_resource path
  @destinations path |> File.read!() |> Jason.decode!()
  @reviewed %{"RU" => ~D[2026-12-30], "DE" => ~D[2026-12-30]}
  @russian_mfa "https://www.kdmid.ru/info-for-traveling-abroad/reference-information-for-traveling-abroad/list-of-countries-with-simplified-entry/"
  @iata "https://www.iata.org/en/services/compliance/timatic/travel-documentation/"
  @sources %{
    {"JP", "DE"} => "https://www.mofa.go.jp/j_info/visit/visa/short/novisa.html",
    {"JP", "RU"} => "https://www.mofa.go.jp/j_info/visit/visa/short/russia.html",
    {"TR", "RU"} => "https://www.mfa.gov.tr/visa-information-for-foreigners.en.mfa",
    {"IL", "RU"} => "https://embassies.gov.il/russia/en/node/7409",
    {"PL", "RU"} =>
      "https://www.gov.pl/web/diplomacy/deputy-minister-marcin-bosacki-at-fac-meeting-in-Luxembourg",
    {"NO", "RU"} =>
      "https://www.regjeringen.no/en/whats-new/restricting-the-possibilities-of-entry-for-russian-citizens/id3040398/",
    {"FI", "RU"} =>
      "https://um.fi/current-affairs/-/asset_publisher/gc654PySnjTX/content/id/132113146"
  }

  @spec reviewed(String.t()) :: Date.t()
  def reviewed(passport), do: Map.fetch!(@reviewed, passport)

  @spec for_country(String.t(), Date.t()) :: [map()]
  def for_country(iso, today) do
    entry = Map.get(@destinations, iso, %{})

    for passport <- ~w(RU DE) do
      date = reviewed(passport)
      rule = entry[passport]
      fresh = rule && Date.diff(today, date) in 0..7
      source = @sources[{iso, passport}] || source(entry, passport)

      %{
        passport: passport,
        rule: if(fresh, do: rule),
        reviewed: if(fresh, do: date),
        source: source,
        iata?: source == @iata
      }
    end
  end

  defp source(%{"DE" => "eu"}, "DE"),
    do: "https://europa.eu/youreurope/citizens/travel/entry-exit/eu-citizen/index_en.htm"

  defp source(%{"office" => id}, "DE"), do: "https://www.auswaertiges-amt.de/" <> id
  defp source(%{"RU" => _}, "RU"), do: @russian_mfa
  defp source(_, _), do: @iata
end
