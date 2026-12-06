defmodule HamsterTravel.Planning.ProfilePlacesTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Geo.{City, Country}
  alias HamsterTravel.Planning.{Destination, ProfilePlaces, Trip}

  test "merges overlapping calendar days across stays, cities and repeated trips" do
    germany = %Country{iso: "DE", name: "Germany", name_ru: "Германия"}
    france = %Country{iso: "FR", name: "France", name_ru: "Франция"}
    berlin = city(1, "Berlin", "Берлин", germany)
    munich = city(2, "Munich", "Мюнхен", germany)
    paris = city(3, "Paris", "Париж", france)

    trips = [
      trip(~D[2026-01-01], 10, [
        destination(berlin, 0, 3),
        destination(berlin, 1, 4),
        destination(munich, 4, 6),
        destination(paris, 6, 8)
      ]),
      trip(~D[2026-01-05], 3, [destination(berlin, 0, 2)])
    ]

    rankings = ProfilePlaces.build(trips, "ru")

    assert rankings.countries == [
             %{iso: "DE", name: "Германия", days: 7},
             %{iso: "FR", name: "Франция", days: 3}
           ]

    assert Enum.map(rankings.cities, &{&1.name, &1.days, &1.country_name}) == [
             {"Берлин", 7, "Германия"},
             {"Мюнхен", 3, "Германия"},
             {"Париж", 3, "Франция"}
           ]
  end

  test "uses inclusive days, clips stays to the trip and deduplicates across calendar years" do
    berlin = city(1, "Berlin", "Берлин", %Country{iso: "DE", name: "Germany"})

    trips = [
      trip(~D[2025-12-30], 5, [destination(berlin, -2, 100), destination(berlin, 4, 1)]),
      trip(~D[2026-01-01], 3, [destination(berlin, 0, 2)]),
      trip(nil, 10, [destination(berlin, 0, 9)]),
      trip(~D[2026-02-01], nil, [destination(berlin, 0, 9)]),
      trip(~D[2026-02-01], 3, [%Destination{city: nil, start_day: 0, end_day: 2}])
    ]

    rankings = ProfilePlaces.build(trips, "en")
    assert [%{days: 5}] = rankings.countries
    assert [%{days: 5}] = rankings.cities
    assert ProfilePlaces.build([], "en") == %{countries: [], cities: []}
    assert ProfilePlaces.build([%Trip{}], "en") == %{countries: [], cities: []}
  end

  test "returns five places and distinguishes cities with the same name" do
    destinations =
      ["AA", "AB", "AC", "AD", "AE", "AF", "AG"]
      |> Enum.with_index(1)
      |> Enum.map(fn {iso, index} ->
        country = %Country{iso: iso, name: "Country #{iso}"}
        destination(city(index, "Springfield", "Спрингфилд", country), 0, index - 1)
      end)

    rankings = ProfilePlaces.build([trip(~D[2026-01-01], 10, destinations)], "en")

    assert Enum.map(rankings.countries, & &1.iso) == ["AG", "AF", "AE", "AD", "AC"]
    assert Enum.map(rankings.cities, & &1.id) == [7, 6, 5, 4, 3]
    assert Enum.map(rankings.cities, & &1.days) == [7, 6, 5, 4, 3]
  end

  defp city(id, name, name_ru, country) do
    %City{id: id, name: name, name_ru: name_ru, country_code: country.iso, country: country}
  end

  defp destination(city, first, last),
    do: %Destination{city: city, start_day: first, end_day: last}

  defp trip(date, duration, destinations),
    do: %Trip{start_date: date, duration: duration, destinations: destinations}
end
