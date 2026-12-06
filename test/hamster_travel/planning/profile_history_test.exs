defmodule HamsterTravel.Planning.ProfileHistoryTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Geo.{City, Country}
  alias HamsterTravel.Planning.{Destination, ProfileHistory, Trip}

  test "counts each trip once in its start year using unique itinerary days for its main country" do
    germany = %Country{iso: "DE", name: "Germany", name_ru: "Германия"}
    france = %Country{iso: "FR", name: "France", name_ru: "Франция"}

    cross_year = %Trip{
      start_date: ~D[2023-12-30],
      end_date: ~D[2024-01-06],
      destinations: [
        destination(germany, 0, 2),
        destination(germany, 0, 2),
        destination(france, 3, 6)
      ]
    }

    tied = %Trip{
      start_date: ~D[2023-02-01],
      destinations: [destination(france, 0, 1), destination(germany, 2, 3)]
    }

    unknown = %Trip{start_date: ~D[2025-01-01], countries: []}

    assert [
             %{
               year: 2023,
               total: 2,
               countries: [
                 %{iso: "DE", name: "Германия", count: 1},
                 %{iso: "FR", name: "Франция", count: 1}
               ]
             },
             %{year: 2025, total: 1, countries: [%{iso: nil, name: nil, count: 1}]}
           ] = ProfileHistory.build([unknown, cross_year, tied], "ru")
  end

  test "empty and undated histories do not invent calendar years" do
    assert ProfileHistory.build([], "en") == []
    assert ProfileHistory.build([%Trip{start_date: nil}], "en") == []
  end

  defp destination(country, first, last) do
    %Destination{city: %City{country: country}, start_day: first, end_day: last}
  end
end
