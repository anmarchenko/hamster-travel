defmodule AtlasAudit do
  @moduledoc """
  Compare the atlas with published data. Differences are leads for verification.
  Only the caller writes a report. No database or running Phoenix app is required.
  """

  alias HamsterTravel.Geo.{Capitals, CountryProfile}
  alias HamsterTravelWeb.AtlasLive.Cover

  @sources [
    geonames: "https://download.geonames.org/export/dump/countryInfo.txt",
    annexare: "https://cdn.jsdelivr.net/npm/countries-list@latest/countries.min.json",
    rest:
      "https://raw.githubusercontent.com/restcountries/restcountries/master/src/main/resources/countriesV3.1.json",
    cldr: "https://cdn.jsdelivr.net/npm/cldr-core@latest/supplemental/territoryInfo.json",
    domains: "https://data.iana.org/TLD/tlds-alpha-by-domain.txt",
    tzdb: "https://data.iana.org/time-zones/tzdb/version"
  ]

  def fetch do
    Map.new(@sources, fn {source, url} ->
      IO.puts(:stderr, "Reading #{url}")

      case Req.get(url, decode_body: false, receive_timeout: 30_000, max_retries: 2) do
        {:ok, %{status: 200, body: body}} -> {source, parse(source, body)}
        {:ok, %{status: status}} -> raise "#{source} returned HTTP #{status}"
        {:error, reason} -> raise "#{source} failed: #{Exception.message(reason)}"
      end
    end)
  end

  def parse(:geonames, body) do
    body
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reject(&String.starts_with?(&1, "#"))
    |> Enum.map(fn line ->
      [iso, _, _, _, _, capital, _, population, _, _, _, _, _, _, _, _, _ | _] =
        String.split(line, "\t")

      {iso, %{capital: String.trim(capital), population: String.to_integer(population)}}
    end)
    |> Enum.reject(fn {iso, _} -> iso in ~w(AN CS) end)
    |> index!(:geonames)
  end

  def parse(:rest, body) do
    body
    |> Jason.decode!()
    |> Enum.map(fn %{"cca2" => iso, "car" => %{"side" => side}} = record
                   when side in ~w(left right) ->
      {iso, %{side: side, capitals: record["capital"] || []}}
    end)
    |> index!(:rest)
  end

  def parse(:annexare, body), do: body |> Jason.decode!() |> index!(:annexare)

  def parse(:cldr, body) do
    %{"supplemental" => %{"territoryInfo" => territories}} = Jason.decode!(body)

    for {iso, data} <- territories, into: %{} do
      languages =
        for {tag, %{"_officialStatus" => "official"}} <- data["languagePopulation"] || %{},
            uniq: true do
          tag |> String.split(["_", "-"], parts: 2) |> hd()
        end

      {iso, Enum.sort(languages)}
    end
    |> index!(:cldr)
  end

  def parse(:domains, body) do
    codes =
      for code <- String.split(body, ~r/\r?\n/), Regex.match?(~r/^[A-Z]{2}$/, code), do: code

    index!(Enum.map(codes, &{&1, true}), :domains)
  end

  def parse(:tzdb, body) do
    version = String.trim(body)
    unless Regex.match?(~r/^\d{4}[a-z]+$/, version), do: raise("Invalid IANA tzdb version")
    version
  end

  defp index!(rows, source) do
    index = Map.new(rows)

    if map_size(index) < 230 or map_size(index) != Enum.count(rows) or
         Enum.any?(Map.keys(index), &(not Regex.match?(~r/^[A-Z]{2}$/, &1))) do
      raise "Incomplete or duplicate #{source} records"
    end

    index
  end

  def atlas(iso) do
    profile = CountryProfile.for_country(iso, DateTime.utc_now())

    %{
      native: profile.local_name,
      phones: profile.calling_codes,
      side: profile.driving_side && to_string(profile.driving_side),
      domain: profile.domain,
      languages: Enum.sort(profile.official_languages),
      capitals: Capitals.names(iso, "en"),
      russian: Capitals.names(iso, "ru"),
      cover: Cover.scene(iso),
      offsets: profile.utc_offsets
    }
  end

  def compare(iso, local, sources) do
    geo = Map.fetch!(sources.geonames, iso)
    entry = Map.fetch!(sources.annexare, iso)
    other = Map.fetch!(sources.rest, iso)
    domain = if iso == "GB", do: "UK", else: iso
    delegated = if sources.domains[domain], do: "." <> String.downcase(domain)
    phones = entry["phone"] |> Enum.map(&to_string/1) |> Enum.sort()
    prefixes = local.phones |> Enum.map(&String.replace(&1, ~r/[+ ]/, "")) |> Enum.sort()

    [
      {"capital", local.capitals, geo.capital, "GeoNames"},
      {"capitals", Enum.sort(local.capitals), Enum.sort(other.capitals), "REST Countries"},
      {"native", local.native, String.replace(entry["native"], ~r/[\x{200E}\x{200F}]/u, ""),
       "Annexare"},
      {"phone", prefixes, phones, "Annexare"},
      {"side", local.side, other.side, "REST Countries"},
      {"domain", local.domain, delegated, "IANA"},
      {"official", local.languages, Map.fetch!(sources.cldr, iso), "CLDR"}
    ]
    |> Enum.reject(fn
      {"capital", capitals, name, _} -> name in capitals or name == ""
      {_, current, upstream, _} -> current == upstream
    end)
    |> Enum.map(fn {field, current, upstream, source} ->
      [iso, field, current, upstream, source]
    end)
  end

  defp populated_codes(data) do
    Enum.sort(for {iso, geo} <- data, geo.population > 0, do: iso)
  end

  def report(sources) do
    fixture = File.read!("test/support/test_data/geonames/countryInfo.txt")
    expected = populated_codes(parse(:geonames, fixture))
    codes = populated_codes(sources.geonames)

    if expected != codes do
      raise "Review GeoNames coverage before continuing. Added #{inspect(codes -- expected)}, " <>
              "missing #{inspect(expected -- codes)}"
    end

    version = Tz.iana_version()
    tz = if version == sources.tzdb, do: [], else: [["*", "tzdb", version, sources.tzdb, "IANA"]]

    rows =
      for iso <- codes do
        local = atlas(iso)

        if local.native in [nil, ""] or local.phones == [] or local.offsets == [] or
             local.cover != String.downcase(iso) or
             not File.regular?("priv/static/images/atlas/#{local.cover}.svg") or
             Enum.any?(local.capitals ++ local.russian, &(String.trim(&1) == "")) do
          raise "Incomplete atlas profile for #{iso}. Check capitals, profile, zones and cover."
        end

        compare(iso, local, sources)
      end

    IO.puts(:stderr, "Checked #{length(rows)} populated GeoNames entries.")
    Enum.sort(tz ++ offset_checks(version) ++ Enum.concat(rows))
  end

  # Older checkouts can run these helpers before the atlas corrections land.
  defp offset_checks(version) when version in ~w(2026d 2026e) do
    winter = ~U[2026-12-30 12:00:00Z]
    cuba = CountryProfile.for_country("CU", winter).utc_offsets

    winnipeg =
      if function_exported?(CountryProfile, :city_offset, 3),
        do: CountryProfile.city_offset("America/Winnipeg", "CA", winter)

    for {iso, zone, actual, expected} <- [
          {"CU", "America/Havana", cuba, [-240]},
          {"CA", "America/Winnipeg", winnipeg, -300}
        ],
        actual != expected do
      [iso, "offset_2026_12_30", actual, expected, "IANA #{zone}"]
    end
  end

  defp offset_checks(_version), do: []
end
