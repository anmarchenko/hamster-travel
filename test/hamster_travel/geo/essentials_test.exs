defmodule HamsterTravel.Geo.EssentialsTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Geo.{Essentials, TouristVisas, TravelAdvice}

  test "each station has twelve monthly temperatures and precipitation totals" do
    data = "priv/atlas/essentials.json" |> File.read!() |> Jason.decode!()
    assert map_size(data) > 200

    for {iso, entry} <- data do
      assert iso =~ ~r/^[A-Z]{2}$/
      if slug = entry["advice"], do: assert(slug =~ ~r/^[a-z0-9-]+$/)

      if climate = entry["climate"] do
        assert length(climate["temp"]) == 12
        assert length(climate["precip"]) == 12
        assert Enum.all?(climate["temp"], &(is_number(&1) and &1 >= -60 and &1 <= 50))
        assert Enum.all?(climate["precip"], &(is_number(&1) and &1 >= 0 and &1 < 2000))
      end
    end

    jp = Essentials.for_country("JP", Date.utc_today())
    assert hd(jp.climate.months) == {{5.4, 59.7}, 1}
    assert jp.power == ["Japan", "A, B", "100 V", "50 Hz / 60 Hz"]
    assert is_nil(Essentials.for_country("XX", Date.utc_today()).climate)
  end

  test "seasonal advice has an official source, localized labels and valid periods" do
    entries = "priv/atlas/seasons.json" |> File.read!() |> Jason.decode!()
    countries = "priv/atlas/discovery.json" |> File.read!() |> Jason.decode!()

    for {iso, guides} <- entries do
      assert Map.has_key?(countries, iso)
      assert guides != []
      assert Essentials.for_country(iso, Date.utc_today()).seasons == guides

      for guide <- guides do
        assert %URI{scheme: "https", host: host} = URI.parse(guide["source"])
        assert is_binary(host) and host != ""
        assert String.trim(guide["publisher"]) != ""
        assert [_ | _] = guide["periods"]

        for period <- guide["periods"] do
          for lang <- ~w(en ru), do: assert(String.trim(period[lang]) != "")

          case period do
            %{"months" => ranges} ->
              assert [_ | _] = ranges
              assert Enum.all?(ranges, fn [a, b] -> a in 1..12 and b in 1..12 and a != b end)

            %{"dates" => dates} ->
              for lang <- ~w(en ru), do: assert(String.trim(dates[lang]) != "")
          end
        end
      end
    end
  end

  test "both passport rules have independent review dates and expire to source links" do
    for code <- ~w(RU DE) do
      date = TouristVisas.reviewed(code)

      lookup = fn offset ->
        TouristVisas.for_country("JP", Date.add(date, offset))
        |> Enum.find(&(&1.passport == code))
      end

      assert %{rule: rule, source: source, reviewed: ^date} = lookup.(7)
      assert rule == if(code == "RU", do: "japan", else: "90")

      for offset <- [-1, 8] do
        assert %{rule: nil, source: ^source, reviewed: nil} = lookup.(offset)
      end
    end
  end

  test "travel restrictions, authorizations and free movement are distinct" do
    for {iso, expected} <- [
          {"PL", ["poland", "eu"]},
          {"AT", ["schengen", "eu"]},
          {"US", ["visa", "esta"]},
          {"CA", ["visa", "canada"]},
          {"XX", [nil, nil]}
        ] do
      actual =
        for code <- ~w(RU DE) do
          rules = TouristVisas.for_country(iso, TouristVisas.reviewed(code))
          Enum.find(rules, &(&1.passport == code)).rule
        end

      assert expected == actual
    end
  end

  test "every mapped destination has a dated weekly advisory and expires to a source link" do
    data = File.read!("priv/atlas/essentials.json") |> Jason.decode!()
    snapshot = File.read!("priv/atlas/advisories.json") |> Jason.decode!()
    checked = Date.from_iso8601!(snapshot["checked"])

    for {iso, %{"advice" => slug}} <- data do
      report = snapshot["reports"][slug]
      assert Date.compare(Date.from_iso8601!(report["updated"]), checked) != :gt
      assert %{checked: ^checked} = advisory = Essentials.for_country(iso, checked).advisory
      assert advisory.level == report["level"]
      assert advisory.regional? == report["regional"]
      assert TravelAdvice.for_destination(slug, Date.add(checked, 7)) == advisory
      refute TravelAdvice.for_destination(slug, Date.add(checked, 8))
      refute TravelAdvice.for_destination(slug, Date.add(checked, -1))
    end

    refute TravelAdvice.for_destination(nil, checked)
    refute TravelAdvice.for_destination("missing", checked)
  end
end
