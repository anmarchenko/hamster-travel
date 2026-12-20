defmodule HamsterTravel.Places.SearchQueriesTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Places.SearchQueries

  test "lodging descriptors and parenthetical notes yield bounded name fallbacks" do
    opts = [city: "Yamanouchi", country_codes: ["JP"], bias: {36.7, 138.4}]

    [{shortened, scoped}, {original, unbiassed}] =
      SearchQueries.fallbacks("Suminoyu Ryokan (Shibu Onsen)", :accommodation, opts)

    assert shortened == "Suminoyu, Yamanouchi"
    assert scoped[:country_codes] == ["JP"]
    assert original == "Suminoyu Ryokan (Shibu Onsen)"
    assert unbiassed[:country_codes] == ["JP"]
    assert unbiassed[:bias] == nil
  end

  test "station fallbacks retain distinctive names and country scope" do
    [{query, _}, {_, options}] =
      SearchQueries.fallbacks("Victoria Coach Station", :bus_station,
        city: "London",
        country_codes: ["GB"]
      )

    assert query == "Victoria, London"
    assert options[:country_codes] == ["GB"]
  end
end
