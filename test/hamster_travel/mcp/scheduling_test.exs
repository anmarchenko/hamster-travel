defmodule HamsterTravel.Mcp.SchedulingTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Mcp
  alias HamsterTravel.Planning

  setup do
    geonames_fixture()
    %{user: user_fixture(), city: HamsterTravel.Geo.find_city_by_geonames_id("2950159")}
  end

  test "checkout day produces the intended nights and survives partial patches", %{user: user} do
    {:ok, created} = create(user, [stay(0, 2)])
    [receipt] = created.results
    saved = hd(Planning.get_trip!(created.trip_id).accommodations)
    assert {saved.start_day, saved.end_day} == {0, 1}
    assert saved.end_day - saved.start_day + 1 == 2
    assert [%{start_day: 0, end_day: 2}] = read(user, created).accommodations.items
    assert [] == read(user, created, %{"days" => [2]}).accommodations.items

    {:ok, updated} = patch(user, created, "accommodation", receipt.id, %{"name" => "Renamed"})
    assert [%{start_day: 0, end_day: 2}] = read(user, updated).accommodations.items

    {:ok, updated} = patch(user, updated, "accommodation", receipt.id, %{"start_day" => 1})
    assert [%{start_day: 1, end_day: 2}] = read(user, updated).accommodations.items

    assert {:error, %{code: "invalid_arguments", path: "end_day", index: 0}} =
             patch(user, updated, "accommodation", receipt.id, %{"end_day" => 1})

    assert {:error, %{code: "invalid_arguments", path: "end_day"}} =
             patch(user, updated, "accommodation", receipt.id, %{"start_day" => 2})

    {:ok, updated} = patch(user, updated, "accommodation", receipt.id, %{"end_day" => 3})
    assert [%{start_day: 1, end_day: 3}] = read(user, updated).accommodations.items
    assert hd(Planning.get_trip!(created.trip_id).accommodations).end_day == 2
  end

  test "checkout may follow the final itinerary night, with a maximum of thirty", %{user: user} do
    {:ok, created} = create(user, [stay(29, 30)], 30)
    assert [%{start_day: 29, end_day: 30}] = read(user, created).accommodations.items
    assert hd(Planning.get_trip!(created.trip_id).accommodations).end_day == 29

    assert {:error, %{code: "invalid_arguments"}} = create(user, [stay(2, 2)])
    assert {:error, %{code: "invalid_arguments"}} = create(user, [stay(2, 1)])
    assert {:error, %{code: "invalid_arguments"}} = create(user, [stay(0, 4)])
  end

  test "local clock inputs and MCP reads match the web form", %{user: user, city: city} do
    {:ok, created} = create(user, [flight(city, "09:15", "10:25")])
    saved = hd(Planning.get_trip!(created.trip_id).transfers)
    assert saved.departure_time == ~U[1970-01-01 09:15:00Z]
    assert saved.arrival_time == ~U[1970-01-01 10:25:00Z]

    assert [%{departure_time: "09:15", arrival_time: "10:25"}] =
             read(user, created).transfers.items

    {:ok, updated} = patch(user, created, "transfer", saved.id, %{"arrival_time" => "11:10"})
    edited = hd(Planning.get_trip!(created.trip_id).transfers)
    assert edited.departure_time == saved.departure_time
    assert edited.arrival_time == ~U[1970-01-01 11:10:00Z]

    assert [%{departure_time: "09:15", arrival_time: "11:10"}] =
             read(user, updated).transfers.items

    {:ok, browser_edit} =
      Planning.update_transfer(edited, %{"departure_time" => "09:30", "arrival_time" => "11:20"})

    assert browser_edit.departure_time == ~U[1970-01-01 09:30:00Z]

    assert [%{departure_time: "09:30", arrival_time: "11:20"}] =
             read(user, updated).transfers.items
  end

  test "invalid local clocks and dated timestamps fail atomically", %{user: user, city: city} do
    for value <- [
          "9:00",
          "24:00",
          "09:60",
          "09:00:00",
          "2027-01-22T09:00:00",
          "2027-01-22T09:00:00+01:00"
        ] do
      assert {:error, %{code: "invalid_arguments"}} =
               create(user, [flight(city, value, "10:00")])
    end
  end

  defp create(user, items, duration \\ 3) do
    Mcp.call(user, ~w(travel:read travel:write), "create_trip", %{
      "request_id" => Ecto.UUID.generate(),
      "trip" => %{"name" => "Scheduled weekend", "duration" => duration},
      "items" => items
    })
  end

  defp patch(user, receipt, type, id, data) do
    Mcp.call(user, ~w(travel:read travel:write), "update_trip", %{
      "request_id" => Ecto.UUID.generate(),
      "trip_id" => receipt.trip_id,
      "expected_revision" => receipt.revision,
      "items" => [%{"type" => type, "id" => id, "data" => data}]
    })
  end

  defp read(user, receipt, extra \\ %{}) do
    {:ok, result} =
      Mcp.call(
        user,
        ["travel:read"],
        "get_trip",
        Map.merge(%{"trip_id" => receipt.trip_id}, extra)
      )

    result
  end

  defp stay(checkin, checkout),
    do: %{
      "type" => "accommodation",
      "data" => %{"name" => "Hotel", "start_day" => checkin, "end_day" => checkout}
    }

  defp flight(city, departure, arrival),
    do: %{
      "type" => "transfer",
      "data" => %{
        "transport_mode" => "flight",
        "day_index" => 0,
        "departure_city_id" => city.id,
        "arrival_city_id" => city.id,
        "departure_time" => departure,
        "arrival_time" => arrival
      }
    }
end
