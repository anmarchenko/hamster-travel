defmodule HamsterTravel.GeoTest do
  use HamsterTravel.DataCase
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Geo

  describe "countries" do
    alias HamsterTravel.Geo.{City, Country, Region}

    setup do
      geonames_fixture()

      :ok
    end

    test "list_countries/0 returns all countries imported from geonames" do
      assert Enum.count(Geo.list_countries()) == 246
    end

    test "GDP ranks cover a single year across all sources and exclude missing entries" do
      countries = Geo.list_countries()
      values = countries |> Enum.map(&Geo.gdp_per_capita/1) |> Enum.reject(&is_nil/1)
      assert length(values) == 213
      assert Enum.all?(values, &match?(%{year: 2024, usd: usd} when usd > 0, &1))

      for {iso, rank, source} <- [{"MC", 1, :un}, {"TW", 45, :imf}, {"TZ", 183, :world_bank}] do
        country = Geo.find_country_by_iso(iso)
        assert Geo.gdp_per_capita(country).source == source
        assert Geo.country_rankings(country, countries).gdp == {rank, 213}
      end

      assert %{usd: 6621, source: :un} = Geo.gdp_per_capita(%Country{iso: "XK"})
      assert Geo.gdp_per_capita(%Country{iso: "VA"}) == nil
    end

    test "imports fractional square kilometres and population" do
      country = Geo.find_country_by_iso("VA")
      assert Decimal.equal?(country.area_km2, Decimal.new("0.44"))
      assert country.population == 921
    end

    test "country rankings count strictly larger values and exclude missing data from totals" do
      country = %Country{area_km2: Decimal.new("1.95"), population: 100}

      countries = [
        country,
        %Country{area_km2: Decimal.new("1.950"), population: 100},
        %Country{area_km2: Decimal.new("0.44"), population: 200},
        %Country{area_km2: Decimal.new(10), population: 20},
        %Country{area_km2: Decimal.new(20), population: 10},
        %Country{}
      ]

      assert Geo.country_rankings(country, countries) == %{
               population: {2, 5},
               density: {2, 5},
               gdp: nil,
               area: {3, 5}
             }

      assert Geo.country_rankings(%Country{}, countries) == %{
               gdp: nil,
               area: nil,
               population: nil,
               density: nil
             }
    end

    test "continent rankings include territories and skip missing values for each measure" do
      countries = Geo.list_countries()
      germany = Geo.find_country_by_iso("DE")
      vatican = Geo.find_country_by_iso("VA")

      assert Geo.continent_rankings(germany, countries) == %{
               area: {6, 53},
               density: {13, 53},
               population: {2, 53},
               gdp: {15, 46}
             }

      assert Geo.continent_rankings(vatican, countries).gdp == nil
      assert Geo.continent_rankings(vatican, countries).area == {53, 53}
    end

    test "ranks unrounded densities and ignores zero or missing area" do
      country = %Country{population: 102, area_km2: Decimal.new(10)}
      larger = %Country{population: 104, area_km2: Decimal.new(10)}
      smaller = %Country{population: 101, area_km2: Decimal.new(10)}
      assert Geo.country_rankings(country, [larger, country, smaller]).density == {2, 3}
      assert Decimal.equal?(Geo.population_density(country), Decimal.new("10.2"))
      assert is_nil(Geo.population_density(%{country | area_km2: Decimal.new(0)}))
      assert is_nil(Geo.population_density(%{country | area_km2: nil}))
    end

    test "only includes countrywide official languages, merging script variants" do
      assert Geo.country_profile(%Country{iso: "BA"}).official_languages == ~w(bs hr sr)
      assert Geo.country_profile(%Country{iso: "FR"}).official_languages == ~w(fr)
      assert Geo.country_profile(%Country{iso: "DE"}).official_languages == ~w(de)
      assert Geo.country_profile(%Country{iso: "AU"}).official_languages == []
      assert Geo.country_profile(%Country{iso: "US"}).official_languages == ~w(en)
      assert length(Geo.country_profile(%Country{iso: "ZA"}).official_languages) == 12
    end

    test "returns current offsets in minutes, including seasonal and fractional offsets" do
      germany = %Country{iso: "DE"}
      assert Geo.country_profile(germany, ~U[2026-01-15 12:00:00Z]).utc_offsets == [60]
      assert Geo.country_profile(germany, ~U[2026-07-15 12:00:00Z]).utc_offsets == [120]
      assert Geo.country_profile(%Country{iso: "NP"}).utc_offsets == [345]
      assert Geo.country_profile(%Country{iso: "GB"}).domain == ".uk"
      assert Geo.country_profile(%Country{iso: "XK"}).domain == nil
    end

    test "applies the 2026 winter changes to both destinations and home cities" do
      cuba = %Country{iso: "CU"}
      winnipeg = %City{country_code: "CA", time_zone: "America/Winnipeg"}

      for {instant, havana_offset, winnipeg_offset} <- [
            {~U[2026-01-15 12:00:00Z], -300, -360},
            {~U[2026-11-01 07:00:00Z], -240, -300},
            {~U[2026-12-30 12:00:00Z], -240, -300},
            {~U[2027-03-14 05:00:00Z], -240, -300},
            {~U[2027-11-07 05:00:00Z], -300, -300}
          ] do
        profile = Geo.country_profile(cuba, instant)
        assert profile.utc_offsets == [havana_offset]

        assert Geo.time_differences(profile, winnipeg, instant) == [
                 havana_offset - winnipeg_offset
               ]
      end
    end

    test "compares the city and destination at the same instant, including daylight saving" do
      winter = ~U[2026-01-15 12:00:00Z]
      summer = ~U[2026-07-15 12:00:00Z]
      berlin = Geo.find_city_by_geonames_id("2950159")
      assert berlin.time_zone == "Europe/Berlin"
      nepal = %Country{iso: "NP"}
      assert Geo.time_differences(Geo.country_profile(nepal, winter), berlin, winter) == [285]
      assert Geo.time_differences(Geo.country_profile(nepal, summer), berlin, summer) == [225]

      new_york = %City{country_code: "US", time_zone: "America/New_York"}
      germany = Geo.country_profile(%Country{iso: "DE"}, winter)
      assert Geo.time_differences(germany, new_york, winter) == [360]
      assert Geo.time_differences(germany, %{berlin | time_zone: nil}, winter) == [0]
      assert Geo.time_differences(germany, %{new_york | time_zone: nil}, winter) == []
      assert Geo.time_differences(germany, nil, winter) == []
    end

    test "all imported countries have a local name, calling prefixes and UTC offsets" do
      for country <- Geo.list_countries() do
        profile = Geo.country_profile(country)
        assert is_binary(profile.local_name), country.iso
        assert profile.calling_codes != [], country.iso
        assert profile.utc_offsets != [], country.iso
      end
    end

    test "get_country!/1 returns the country with given id" do
      [country | _] = Geo.list_countries()
      assert Geo.get_country!(country.id) == country
    end

    test "find_country_by_geonames_id returns the country with given geonames_id" do
      [country | _] = Geo.list_countries()
      assert Geo.find_country_by_geonames_id(country.geonames_id) == country
    end

    test "find_country_by_geonames_id returns nil if the country with given geonames_id does not exist" do
      assert Geo.find_country_by_geonames_id("999999999") == nil
    end

    test "find_country_by_iso returns the country with given iso" do
      assert %Country{name: "Germany", name_ru: "Германия"} = Geo.find_country_by_iso("DE")
    end

    test "find_country_by_iso returns nil if the country with given iso does not exist" do
      assert Geo.find_country_by_iso("ZZ") == nil
    end

    test "list_country_iso_codes/0 returns all country ISO codes ordered alphabetically" do
      assert Enum.count(Geo.list_country_iso_codes()) == 246
      assert ["AD", "AE", "AF"] == Enum.take(Geo.list_country_iso_codes(), 3)
    end

    test "find_region_by_code_and_country/2" do
      assert %Region{name: "Saxony", name_ru: "Саксония"} =
               Geo.find_region_by_code_and_country("13", "DE")

      assert Geo.find_region_by_code_and_country("xx", "DE") == nil
    end

    test "search_cities/1" do
      assert [
               %City{
                 name: "Berlin",
                 region_name: "Land Berlin",
                 name_ru: "Берлин",
                 region_name_ru: "Берлин"
               },
               %City{name: "Bergedorf", region_name: "Free and Hanseatic City of Hamburg"},
               %City{name: "Bergisch Gladbach", region_name: "Nordrhein-Westfalen"}
             ] = Geo.search_cities("ber")

      assert [
               %City{name: "Bergedorf", region_name: "Free and Hanseatic City of Hamburg"},
               %City{name: "Bergisch Gladbach", region_name: "Nordrhein-Westfalen"}
             ] = Geo.search_cities("berg")

      assert [] = Geo.search_cities("berr")
    end

    test "search_cities/1 in russian" do
      assert [
               %City{
                 name: "Berlin",
                 region_name: "Land Berlin",
                 name_ru: "Берлин",
                 region_name_ru: "Берлин"
               }
             ] = Geo.search_cities("бер")

      assert [] = Geo.search_cities("берр")
    end

    test "get_city/1 returns the city with preloaded country and region fields" do
      # Get a city from the imported geonames_fixture
      berlin = Geo.find_city_by_geonames_id("2950159")

      result = Geo.get_city(berlin.id)
      assert result.id == berlin.id
      assert "Germany" == result.country.name
      assert "Германия" == result.country.name_ru
      assert "Land Berlin" == result.region_name
      assert "Берлин" == result.region_name_ru
    end

    test "get_city/1 returns nil if the city does not exist" do
      assert Geo.get_city(-1) == nil
    end

    test "country_name/2 returns localized country names with fallback" do
      assert Geo.country_name(%Country{name: "France", name_ru: "Франция"}, "ru") == "Франция"
      assert Geo.country_name(%Country{name: "France", name_ru: nil}, "ru") == "France"
      assert Geo.country_name(%Country{name: "France", name_ru: "Франция"}, "en") == "France"
    end

    test "city_name/2 returns localized city names with fallback" do
      assert Geo.city_name(%City{name: "Paris", name_ru: "Париж"}, "ru") == "Париж"
      assert Geo.city_name(%City{name: "Paris", name_ru: nil}, "ru") == "Paris"
      assert Geo.city_name(%City{name: "Paris", name_ru: "Париж"}, "en") == "Paris"
    end

    test "city_text/1 omits the region segment when the city has no matching region" do
      city = %City{
        name: "Paris",
        name_ru: "Париж",
        region_name: nil,
        region_name_ru: nil,
        country: %Country{name: "France", name_ru: "Франция"}
      }

      assert Geo.city_text(city) == "Paris, France"
    end

    test "city_text/1 falls back to country name in russian locale" do
      Gettext.put_locale(HamsterTravel.Utilities.Gettext, "ru")

      on_exit(fn ->
        Gettext.put_locale(HamsterTravel.Utilities.Gettext, "en")
      end)

      city = %City{
        name: "Paris",
        name_ru: "Париж",
        region_name: "Ile-de-France",
        region_name_ru: "Иль-де-Франс",
        country: %Country{name: "France", name_ru: nil}
      }

      assert Geo.city_text(city) == "Париж, Иль-де-Франс, France"
    end
  end
end
