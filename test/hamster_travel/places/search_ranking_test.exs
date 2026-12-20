defmodule HamsterTravel.Places.SearchRankingTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Places.PlaceSuggestion

  defp place(name, category, attrs \\ []) do
    struct!(
      PlaceSuggestion,
      [name: name, address: "City", category: category, kind: "amenity"] ++ attrs
    )
  end

  defp rank(query, purpose, candidates, opts \\ []) do
    PlaceSuggestion.merge(candidates, [], purpose, Keyword.put(opts, :query, query))
  end

  test "hotel names outrank confident unrelated hotels and generic hotel words" do
    correct = place("Fasano", "accommodation.hotel", confidence: 0.9)
    other = place("Rio's Hotel", "accommodation.hotel", confidence: 1.0, importance: 0.9)

    assert [^correct] =
             rank("Hotel Fasano Rio de Janeiro", :accommodation, [other, correct],
               city: "Rio de Janeiro"
             )

    assert [] == rank("The Silo Hotel", :accommodation, [other], city: "Cape Town")
  end

  test "attraction search rejects infrastructure and recognizes acronyms" do
    museum = place("Museo de Arte Latinoamericano (MALBA)", "entertainment.museum")
    bike = place("MALBA", "rental.bicycle", importance: 0.9)
    cafe = place("Ninina MALBA", "catering.cafe", confidence: 1.0)
    assert [^museum] = rank("MALBA", :activity, [bike, cafe, museum])
  end

  test "specific hotel searches exclude remote branches and preserve exact remote names" do
    wrong = place("HI Truro Hostel", "accommodation.hostel", distance: 360_000)

    assert [] ==
             rank("HI New York City Hostel", :accommodation, [wrong], city: "New York City")

    exact = place("The Rees Hotel", "accommodation.hotel", distance: 60_000)
    assert [^exact] = rank("The Rees Hotel", :accommodation, [exact])
    assert [^wrong] = rank("HI", :accommodation, [wrong])
    assert [^wrong] = rank("HI Truro Hostel", :accommodation, [wrong])
  end

  test "typed food and shop names remain searchable" do
    cafe = place("Ninina MALBA", "catering.cafe")
    museum = place("MALBA", "entertainment.museum")
    assert [^cafe] = rank("Ninina MALBA", :activity, [museum, cafe])
  end

  test "station search retains a locally named alias and drops distant terminals" do
    local = place("InterCity Bus Terminal", "public_transport.bus", distance: 1_000)
    far = place("Napier Local Bus Terminal", "public_transport.bus", distance: 300_000)
    assert [^local] = rank("SkyCity Bus Terminal", :bus_station, [far, local], city: "Auckland")
  end

  test "missing provider distances are computed from the destination coordinates" do
    local = place("InterCity Bus Terminal", "public_transport.bus", lat: -36.848, lon: 174.761)
    far = place("Napier Local Bus Terminal", "public_transport.bus", lat: -39.49, lon: 176.91)

    assert [%{name: "InterCity Bus Terminal", distance: distance}] =
             rank("SkyCity Bus Terminal", :bus_station, [far, local], bias: {-36.8485, 174.7633})

    assert distance < 1_000
  end

  test "provider aliases preserve translated names and city-named venues" do
    statue = place("Christ the Redeemer", "tourism.attraction", aliases: ["Cristo Redentor"])
    assert [^statue] = rank("Cristo Redentor", :activity, [statue])
    museum = place("Melbourne Museum", "entertainment.museum")
    other = place("Immigration Museum", "entertainment.museum", confidence: 1.0)
    assert [^museum] = rank("Melbourne Museum", :activity, [other, museum], city: "Melbourne")
  end

  test "verified airport codes rank before name similarity" do
    airport = place("Heathrow Airport", "airport.international", airport_codes: ["LHR"])
    assert [^airport] = rank("LHR", :airport, [airport])
    assert [] == rank("XYZ", :airport, [airport])
  end

  test "garden intent filters namesakes and destination context removes remote replicas" do
    garden = place("Majorelle Garden", "leisure.park")
    restaurant = place("Majorelle", "catering.restaurant", confidence: 1.0)
    assert [^garden] = rank("Jardin Majorelle", :activity, [restaurant, garden])

    near = place("Statue of Liberty", "tourism.attraction", lat: 40.689, lon: -74.045)
    far = %{near | lat: 48.8, lon: 2.3}

    assert [%{lat: 40.689}] =
             rank("Statue of Liberty", :activity, [far, near], bias: {40.71, -74.0})
  end

  test "hotel point and building representations are grouped within a small distance" do
    first = place("Adlon Kempinski", "accommodation.hotel", lat: 52.516, lon: 13.38)
    second = %{first | name: "Hotel Adlon Kempinski Berlin", lat: 52.51601, category: ""}

    assert [_] =
             rank("Hotel Adlon Kempinski Berlin", :accommodation, [first, second], city: "Berlin")
  end

  test "bilingual duplicates share an identity and distinct colocated businesses remain separate" do
    en =
      place("Louvre Museum", "entertainment.museum",
        lat: 48.86,
        lon: 2.33,
        language: "en",
        confidence: 1.0
      )

    ru = %{en | name: "Лувр", language: "ru"}
    assert [^ru] = rank("Louvre Museum", :activity, [en, ru], language: "ru")
    first = place("Starbucks", "catering.cafe", lat: 48.86, lon: 2.33)
    second = %{first | name: "Starbucks Reserve"}
    assert [^first, ^second] = rank("Starbucks", :activity, [first, second])
  end
end
