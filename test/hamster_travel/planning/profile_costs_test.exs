defmodule HamsterTravel.Planning.ProfileCostsTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Geo.{City, Country}
  alias HamsterTravel.Planning.{Accommodation, Activity, Destination, Expense, ProfileCosts, Trip}

  test "ranks five hotels by converted nightly rate and five activities by converted total" do
    hotels = [hotel(1, 0, 9), hotel(2, 0, 2)] ++ Enum.map(3..7, &hotel(&1, 0, 0))
    activities = Enum.map(1..6, &%Activity{id: &1, name: "Activity #{&1}"})

    expenses = [
      expense(1000, :EUR, accommodation_id: 1),
      expense(660, :USD, accommodation_id: 2),
      expense(500, :EUR, accommodation_id: 3),
      expense(80, :EUR, accommodation_id: 4),
      expense(70, :EUR, accommodation_id: 5),
      expense(60, :EUR, accommodation_id: 6),
      expense(50, :EUR, accommodation_id: 7),
      expense(400, :EUR, activity_id: 1),
      expense(550, :USD, activity_id: 2),
      expense(600, :EUR, activity_id: 3),
      expense(300, :EUR, activity_id: 4),
      expense(200, :EUR, activity_id: 5),
      expense(100, :EUR, activity_id: 6)
    ]

    rankings = ProfileCosts.build([trip(hotels, activities, expenses)], "EUR", "en")
    assert Enum.map(rankings.hotels, & &1.id) == [3, 2, 1, 4, 5]
    assert Enum.map(rankings.activities, & &1.id) == [3, 2, 1, 4, 5]
    assert Money.equal?(Enum.at(rankings.hotels, 1).amount, Money.new(:EUR, 200))
    assert Enum.at(rankings.hotels, 1).nights == 3
    assert Money.equal?(Enum.at(rankings.activities, 1).amount, Money.new(:EUR, 500))
  end

  test "excludes missing, unconvertible and invalid prices without double counting actual entries" do
    hotels = [hotel(1, 0, 0), hotel(2, 0, 0), hotel(3, 1, 0), hotel(4, 0, 0), hotel(5, 0, 0)]

    activities = [
      %Activity{id: 1, name: "Missing conversion"},
      %Activity{id: 2, name: "Refunded"}
    ]

    expenses = [
      expense(100, :EUR, accommodation_id: 1),
      expense(500, :JPY, accommodation_id: 1),
      expense(100, :EUR, accommodation_id: 2),
      expense(-20, :EUR, accommodation_id: 2),
      expense(1000, :EUR, accommodation_id: 2, budget_role: "category_actual"),
      expense(1000, :EUR, accommodation_id: 3),
      expense(0, :EUR, accommodation_id: 4),
      expense(30, :EUR, activity_id: 1),
      expense(500, :JPY, activity_id: 1),
      expense(30, :EUR, activity_id: 2),
      expense(-10, :EUR, activity_id: 2)
    ]

    rankings = ProfileCosts.build([trip(hotels, activities, expenses)], :EUR, "en")
    assert [%{id: 2, amount: amount}] = rankings.hotels
    assert Money.equal?(amount, Money.new(:EUR, 80))
    assert [%{id: 2, amount: amount}] = rankings.activities
    assert Money.equal?(amount, Money.new(:EUR, 20))
    assert ProfileCosts.build([], :EUR, "en") == %{hotels: [], activities: []}
  end

  test "uses Booking.com country codes before itinerary countries and preserves direct property links" do
    hotel = %{hotel(1, 0, 0) | link: "http://www.booking.com/hotel/fr/example.html?lang=en"}
    trip = trip([hotel], [], [expense(100, :EUR, accommodation_id: 1)])
    [entry] = ProfileCosts.build([trip], :EUR, "ru").hotels

    assert entry.country_iso == "FR"
    assert entry.link == hotel.link
  end

  test "preserves saved hotel links and omits missing or unsafe links without changing country matching" do
    germany = country("DE", "Germany", "Германия")
    france = country("FR", "France", "Франция")

    hotels = [
      %{
        hotel(1, 0, 1)
        | name: "Hotel A & B",
          location: %HamsterTravel.Planning.Location{address: "Main Street"},
          link: "https://example.com/hotel"
      },
      hotel(2, 2, 3),
      hotel(3, 0, 3),
      %{hotel(4, 0, 1) | link: "https://booking.com.example.org/hotel/us/fake"},
      %{hotel(5, 0, 1) | link: "javascript:alert(1)"}
    ]

    trip = %{
      trip(hotels, [], Enum.map(1..5, &expense(100, :EUR, accommodation_id: &1)))
      | countries: [france, germany],
        destinations: [destination(germany, 0, 1), destination(france, 2, 3)]
    }

    entries = ProfileCosts.build([trip], :EUR, "ru").hotels |> Map.new(&{&1.id, &1})
    assert entries[1].country_iso == "DE"
    assert entries[1].country_name == "Германия"
    assert entries[2].country_iso == "FR"
    assert entries[3].country_iso == nil
    assert entries[1].link == "https://example.com/hotel"
    assert entries[2].link == nil
    assert entries[3].link == nil
    assert entries[4].link == "https://booking.com.example.org/hotel/us/fake"
    assert entries[4].country_iso == "DE"
    assert entries[5].link == nil
  end

  defp country(iso, name, name_ru), do: %Country{iso: iso, name: name, name_ru: name_ru}

  defp destination(country, first, last),
    do: %Destination{start_day: first, end_day: last, city: %City{country: country}}

  defp hotel(id, first, last),
    do: %Accommodation{id: id, name: "Hotel #{id}", start_day: first, end_day: last}

  defp expense(amount, currency, attrs),
    do: struct!(%Expense{price: Money.new(currency, amount)}, attrs)

  defp trip(hotels, activities, expenses) do
    germany = country("DE", "Germany", "Германия")

    %Trip{
      name: "Holiday",
      slug: "holiday",
      start_date: ~D[2026-01-01],
      accommodations: hotels,
      activities: activities,
      expenses: expenses,
      countries: [germany],
      destinations: [destination(germany, 0, 9)]
    }
  end
end
