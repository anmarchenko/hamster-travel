Code.require_file("../../scripts/atlas_audit.exs", __DIR__)

defmodule AtlasAuditTest do
  use ExUnit.Case, async: true

  test "reads the current profile, translations, and cover from the application" do
    data = AtlasAudit.atlas("BA")
    assert data.languages == ~w(bs hr sr)
    assert data.capitals == ["Sarajevo"]
    assert data.russian == ["Сараево"]
    assert data.offsets != []
    assert data.cover == "ba"
  end

  test "matches country aliases and retains all national languages and capitals" do
    local = %{
      native: "Example",
      capitals: ["A", "B"],
      phones: ["+1 876", "+1 658"],
      side: "left",
      languages: ~w(a b c d),
      domain: ".uk"
    }

    sources = %{
      geonames: %{"GB" => %{capital: "B"}},
      annexare: %{"GB" => %{"native" => "Example", "phone" => [1658, 1876]}},
      rest: %{"GB" => %{side: "left", capitals: ["B", "A"]}},
      cldr: %{"GB" => ~w(a b c d)},
      domains: %{"UK" => true}
    }

    assert AtlasAudit.compare("GB", local, sources) == []
    changed = %{local | languages: ["a"], side: "right"}

    assert AtlasAudit.compare("GB", changed, sources) == [
             ["GB", "side", "right", "left", "REST Countries"],
             ["GB", "official", ["a"], ~w(a b c d), "CLDR"]
           ]
  end

  test "CLDR comparison merges scripts and excludes regional and commonly spoken languages" do
    population = %{
      "bs" => %{"_officialStatus" => "official"},
      "bs_Cyrl" => %{"_officialStatus" => "official"},
      "hr" => %{"_officialStatus" => "official"},
      "sr" => %{"_officialStatus" => "official"},
      "en" => %{"_populationPercent" => "45"},
      "de" => %{"_officialStatus" => "official_regional"},
      "fr" => %{"_officialStatus" => "de_facto_official"}
    }

    territories = Map.new(Map.keys(countries()), &{&1, %{}})
    data = Map.put(territories, "BA", %{"languagePopulation" => population})
    body = Jason.encode!(%{"supplemental" => %{"territoryInfo" => data}})
    assert AtlasAudit.parse(:cldr, body)["BA"] == ~w(bs hr sr)
  end

  test "fails on partial upstream feeds or a missing populated country" do
    assert_raise RuntimeError, ~r/Incomplete/, fn -> AtlasAudit.parse(:domains, "FR\nDE\n") end
    assert_raise RuntimeError, ~r/Invalid IANA/, fn -> AtlasAudit.parse(:tzdb, "<html>") end

    assert_raise RuntimeError, ~r/missing.*FR/, fn ->
      AtlasAudit.report(%{geonames: Map.delete(countries(), "FR")})
    end
  end

  defp countries do
    AtlasAudit.parse(:geonames, File.read!("test/support/test_data/geonames/countryInfo.txt"))
  end
end
