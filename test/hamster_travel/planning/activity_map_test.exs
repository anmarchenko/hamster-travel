defmodule HamsterTravel.Planning.ActivityMapTest do
  use HamsterTravel.DataCase
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.TripTombstone

  setup do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")
    {:ok, _} = Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})
    {:ok, _} = Planning.create_destination(trip, %{city_id: hamburg.id, start_day: 2, end_day: 2})

    first =
      activity_fixture(%{
        trip_id: trip.id,
        day_index: 0,
        name: "Museum",
        location: %{lat: 52.5, lon: 13.4}
      })

    missing = activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Unlocated cafe"})

    last =
      activity_fixture(%{
        trip_id: trip.id,
        day_index: 0,
        name: "Park",
        location: %{lat: 52.51, lon: 13.41}
      })

    other =
      activity_fixture(%{
        trip_id: trip.id,
        day_index: 2,
        name: "Harbour",
        location: %{lat: 53.55, lon: 10.0}
      })

    hotel =
      accommodation_fixture(%{
        trip_id: trip.id,
        start_day: 0,
        end_day: 1,
        location: %{lat: 52.52, lon: 13.42}
      })

    transfer_fixture(%{
      trip_id: trip.id,
      departure_city_id: berlin.id,
      arrival_city_id: hamburg.id,
      departure_location: %{lat: 52.53, lon: 13.43},
      arrival_location: %{lat: 53.54, lon: 10.01}
    })

    %{
      user: user,
      trip: Planning.get_trip!(trip.id),
      berlin: berlin,
      hamburg: hamburg,
      first: first,
      missing: missing,
      last: last,
      other: other,
      hotel: hotel
    }
  end

  test "defaults to all days with stable day colors and contextual pins", ctx do
    map = Planning.activity_map(ctx.trip, %{})
    assert map.scope == "all"
    assert map.day == 0
    assert map.days == [0, 1, 2]
    assert Enum.count(map.pins, &(&1.kind == "activity")) == 3
    assert Enum.count(map.pins, &(&1.kind == "station")) == 2
    assert Enum.count(map.pins, &(&1.kind == "hotel")) == 1

    assert Enum.map(Enum.filter(map.pins, &(&1.kind == "activity" && &1.day == 0)), & &1.number) ==
             [1, 3]

    assert [
             %{from_id: first, to_id: missing, to: nil},
             %{from_id: missing, to_id: last, from: nil}
           ] = map.activity_legs

    assert {first, missing, last} == {ctx.first.id, ctx.missing.id, ctx.last.id}
    assert length(map.legs) == 4
    assert map.hotel_start.hotel.id == ctx.hotel.id
    assert map.hotel_end.hotel.id == ctx.hotel.id
    assert hd(map.legs) == map.hotel_start.leg
    assert List.last(map.legs) == map.hotel_end.leg
    assert map.hotel_start.leg.from == %{lat: 52.52, lon: 13.42}
    assert map.hotel_start.leg.to == %{lat: 52.5, lon: 13.4}
    assert map.hotel_end.leg.from == %{lat: 52.51, lon: 13.41}
    assert map.hotel_end.leg.to == %{lat: 52.52, lon: 13.42}
    assert map.hotel_start.leg.mode == "walking"
    assert map.hotel_end.leg.mode == "walking"
  end

  test "city and day scopes retain optional locations and active day", ctx do
    city =
      Planning.activity_map(ctx.trip, %{"scope" => "city", "city_id" => to_string(ctx.hamburg.id)})

    assert city.day == 2
    assert city.sidebar_days == [2]
    assert Enum.count(city.pins, &(&1.kind == "activity")) == 1
    assert Enum.count(city.pins, &(&1.kind == "station")) == 1
    day = Planning.activity_map(ctx.trip, %{"scope" => "day", "day" => "3"})
    refute Enum.any?(day.pins, &(&1.kind == "station"))
    refute Enum.any?(day.pins, &(&1.kind == "hotel"))
    all = Planning.activity_map(ctx.trip, %{"day" => "3"})

    assert Enum.find(all.pins, &(&1.entity_id == ctx.other.id && &1.kind == "activity")).color ==
             Enum.find(day.pins, &(&1.kind == "activity")).color

    assert Planning.activity_map(ctx.trip, %{"scope" => "garbage", "day" => "-10"}).day == 0
  end

  test "a hotel loop also routes a day with a single activity", ctx do
    hotel =
      accommodation_fixture(%{
        trip_id: ctx.trip.id,
        start_day: 2,
        end_day: 2,
        location: %{lat: 53.55, lon: 10.01}
      })

    map = Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{"day" => "3"})
    assert Enum.map(map.activities, & &1.id) == [ctx.other.id]
    assert map.activity_legs == []
    assert length(map.legs) == 2
    assert map.hotel_start.hotel.id == hotel.id
    assert map.hotel_end.hotel.id == hotel.id
    assert map.hotel_start.leg.to == map.hotel_end.leg.from
    assert map.hotel_start.leg.from == map.hotel_end.leg.to
  end

  test "both endpoints use the current day's hotel when changing cities", ctx do
    activity_fixture(%{
      trip_id: ctx.trip.id,
      day_index: 1,
      name: "Market",
      location: %{lat: 52.51, lon: 13.4}
    })

    next_hotel =
      accommodation_fixture(%{
        trip_id: ctx.trip.id,
        name: "Next hotel",
        start_day: 2,
        end_day: 2,
        location: %{lat: 53.55, lon: 10.01}
      })

    trip = Planning.get_trip!(ctx.trip.id)
    arrival = Planning.activity_map(trip, %{})
    assert arrival.hotel_start.hotel.id == ctx.hotel.id
    assert arrival.hotel_end.hotel.id == ctx.hotel.id
    change = Planning.activity_map(trip, %{"day" => "2"})
    assert change.hotel_start.hotel.id == ctx.hotel.id
    assert change.hotel_end.hotel.id == ctx.hotel.id

    for params <- [
          %{"day" => "3"},
          %{"scope" => "day", "day" => "3"},
          %{"scope" => "city", "city_id" => to_string(ctx.hamburg.id)}
        ] do
      following = Planning.activity_map(trip, params)
      assert following.hotel_start.hotel.id == next_hotel.id
      assert following.hotel_end.hotel.id == next_hotel.id
      assert following.hotel_start.leg.from == %{lat: 53.55, lon: 10.01}
      assert following.hotel_end.leg.to == %{lat: 53.55, lon: 10.01}

      if params["scope"] do
        assert Enum.map(Enum.filter(following.pins, &(&1.kind == "hotel")), & &1.entity_id) ==
                 [next_hotel.id]
      end
    end

    assert ctx.hotel.end_day == 1
    assert next_hotel.end_day == 2
  end

  test "leaving a city without a new booking keeps the route free of its checkout hotel", ctx do
    for params <- [
          %{"day" => "3"},
          %{"scope" => "day", "day" => "3"},
          %{"scope" => "city", "city_id" => to_string(ctx.hamburg.id)}
        ] do
      map = Planning.activity_map(ctx.trip, params)
      assert map.hotel_start == nil
      assert map.hotel_end == nil
      assert map.legs == map.activity_legs

      if params["scope"], do: refute(Enum.any?(map.pins, &(&1.kind == "hotel")))
    end
  end

  test "checkout retains the hotel while visiting the same city", ctx do
    {:ok, _} = Planning.update_accommodation(ctx.hotel, %{end_day: 0})

    activity_fixture(%{
      trip_id: ctx.trip.id,
      day_index: 1,
      name: "Checkout day museum",
      location: %{lat: 52.51, lon: 13.4}
    })

    trip = Planning.get_trip!(ctx.trip.id)

    for trip <- [trip, %{trip | destinations: []}] do
      map = Planning.activity_map(trip, %{"scope" => "day", "day" => "2"})
      assert map.hotel_start.hotel.id == ctx.hotel.id
      assert map.hotel_end.hotel.id == ctx.hotel.id
      assert Enum.any?(map.pins, &(&1.kind == "hotel" && &1.entity_id == ctx.hotel.id))
    end
  end

  test "a new hotel takes both endpoints when changing hotels within a city", ctx do
    hotel =
      accommodation_fixture(%{
        trip_id: ctx.trip.id,
        start_day: 0,
        end_day: 1,
        location: %{lat: 52.52, lon: 13.43}
      })

    map = Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{})
    assert map.hotel_start.hotel.id == hotel.id
    assert map.hotel_end.hotel.id == hotel.id

    {:ok, _} = Planning.update_accommodation(hotel, %{location: nil})
    map = Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{})
    assert map.hotel_start.hotel.id == hotel.id
    assert map.hotel_start.leg.from == nil
    assert map.hotel_end.leg.to == nil
  end

  test "a booked night takes priority over an overlapping stay's checkout", ctx do
    {:ok, _} = Planning.update_accommodation(ctx.hotel, %{start_day: 1, end_day: 1})

    hotel =
      accommodation_fixture(%{
        trip_id: ctx.trip.id,
        start_day: 0,
        end_day: 2,
        location: %{lat: 53.55, lon: 10.01}
      })

    trip = %{Planning.get_trip!(ctx.trip.id) | destinations: []}
    map = Planning.activity_map(trip, %{"day" => "3"})
    assert map.hotel_start.hotel.id == hotel.id
    assert map.hotel_end.hotel.id == hotel.id
  end

  test "empty days and absent bookings keep their activity routing behavior", ctx do
    empty = Planning.activity_map(ctx.trip, %{"day" => "2"})
    assert empty.legs == []
    assert empty.hotel_start == nil
    assert empty.hotel_end == nil
    no_hotel = Planning.activity_map(%{ctx.trip | accommodations: []}, %{})
    assert no_hotel.legs == no_hotel.activity_legs
    assert no_hotel.hotel_start == nil
    assert no_hotel.hotel_end == nil
  end

  test "unlocated hotel endpoints leave route gaps without skipping activities", ctx do
    {:ok, _} = Planning.update_accommodation(ctx.hotel, %{location: nil})
    map = Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{})
    assert map.hotel_start.hotel.id == ctx.hotel.id
    assert map.hotel_start.leg.from == nil
    assert map.hotel_start.leg.to == %{lat: 52.5, lon: 13.4}
    assert map.hotel_end.leg.to == nil
    assert Enum.map(map.activities, & &1.id) == [ctx.first.id, ctx.missing.id, ctx.last.id]
    assert length(map.legs) == 4
    assert Enum.at(map.activity_legs, 0).to == nil
    assert Enum.at(map.activity_legs, 1).from == nil
    only_unlocated = Planning.activity_map(%{ctx.trip | activities: [ctx.missing]}, %{})
    assert only_unlocated.hotel_start.leg.to == nil
    assert only_unlocated.hotel_end.leg.from == nil
    assert length(only_unlocated.legs) == 2
  end

  test "station pins belong to destination cities for outbound and return transfers", ctx do
    trip = trip_fixture(ctx.user, %{})

    {:ok, _} =
      Planning.create_destination(trip, %{city_id: ctx.hamburg.id, start_day: 0, end_day: 2})

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 0,
      transport_mode: "flight",
      departure_city_id: ctx.berlin.id,
      arrival_city_id: ctx.hamburg.id,
      departure_station: "BER home airport",
      arrival_station: "HAM destination airport",
      departure_location: %{lat: 52.3667, lon: 13.5033},
      arrival_location: %{lat: 53.6304, lon: 9.9882}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 2,
      transport_mode: "train",
      departure_city_id: ctx.hamburg.id,
      arrival_city_id: ctx.berlin.id,
      departure_station: "Hamburg destination station",
      arrival_station: "Berlin home station",
      departure_location: %{lat: 53.552, lon: 10.006},
      arrival_location: %{lat: 52.525, lon: 13.369}
    })

    trip = Planning.get_trip!(trip.id)
    expected = MapSet.new(["HAM destination airport", "Hamburg destination station"])

    for params <- [%{}, %{"scope" => "city", "city_id" => to_string(ctx.hamburg.id)}] do
      pins = Planning.activity_map(trip, params).pins
      assert MapSet.new(pins, & &1.name) == expected
    end

    assert Planning.activity_map(trip, %{"scope" => "day"}).pins == []
    assert Planning.activity_map(%{trip | destinations: []}, %{}).pins == []
    assert Enum.all?(trip.transfers, &(&1.departure_location && &1.arrival_location))
  end

  test "directed route modes survive reorder, copying and deletion/restore", ctx do
    assert {:ok, _} =
             Planning.set_activity_route_mode(
               ctx.trip,
               ctx.user,
               ctx.first.id,
               ctx.last.id,
               "driving"
             )

    assert {:ok, _} =
             Planning.set_hotel_route_mode(
               ctx.trip,
               ctx.user,
               ctx.hotel.id,
               ctx.first.id,
               "start",
               "driving"
             )

    assert {:ok, _} = Planning.reorder_activity(ctx.last, 1, ctx.trip, ctx.user)
    trip = Planning.get_trip!(ctx.trip.id)
    assert hd(Planning.activity_map(trip, %{}).activity_legs).mode == "driving"
    assert Planning.activity_map(trip, %{}).hotel_start.leg.mode == "driving"
    assert Planning.activity_map(trip, %{}).hotel_end.leg.mode == "walking"

    attrs =
      Planning.new_trip(trip)
      |> Ecto.Changeset.apply_changes()
      |> Map.from_struct()
      |> Map.take(
        ~w(name status dates_unknown start_date end_date duration currency people_count private)a
      )

    {:ok, copy} = Planning.create_trip(attrs, ctx.user, trip)

    assert hd(Planning.activity_map(Planning.get_trip!(copy.id), %{}).activity_legs).mode ==
             "driving"

    assert Planning.activity_map(Planning.get_trip!(copy.id), %{}).hotel_start.leg.mode ==
             "driving"

    {:ok, _} = Planning.delete_trip(trip)
    tombstone = Repo.get_by!(TripTombstone, original_slug: trip.slug)
    {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)

    assert hd(Planning.activity_map(Planning.get_trip!(restored.id), %{}).activity_legs).mode ==
             "driving"

    assert Planning.activity_map(Planning.get_trip!(restored.id), %{}).hotel_start.leg.mode ==
             "driving"
  end

  test "hotel route choices are directional, optional, and scoped to authorized trip records",
       ctx do
    foreign_hotel = accommodation_fixture()
    foreign_activity = activity_fixture()
    stranger = user_fixture()

    for {user, hotel, activity, direction, mode} <- [
          {stranger, ctx.hotel.id, ctx.first.id, "start", "driving"},
          {ctx.user, foreign_hotel.id, ctx.first.id, "start", "driving"},
          {ctx.user, ctx.hotel.id, foreign_activity.id, "start", "driving"},
          {ctx.user, ctx.hotel.id, ctx.first.id, "invalid", "driving"},
          {ctx.user, ctx.hotel.id, ctx.first.id, "end", "transit"}
        ] do
      assert {:error, _} =
               Planning.set_hotel_route_mode(ctx.trip, user, hotel, activity, direction, mode)
    end

    assert {:ok, _} =
             Planning.set_hotel_route_mode(
               ctx.trip,
               ctx.user,
               ctx.hotel.id,
               ctx.first.id,
               "start",
               "driving"
             )

    assert Planning.activity_map(ctx.trip, %{}).hotel_start.leg.mode == "driving"

    assert {:ok, _} =
             Planning.set_hotel_route_mode(
               ctx.trip,
               ctx.user,
               ctx.hotel.id,
               ctx.first.id,
               "start",
               "walking"
             )

    assert Planning.activity_map(ctx.trip, %{}).hotel_start.leg.mode == "walking"

    assert {:ok, _} =
             Planning.set_hotel_route_mode(
               ctx.trip,
               ctx.user,
               ctx.hotel.id,
               ctx.first.id,
               "end",
               "driving"
             )

    single = Planning.activity_map(%{ctx.trip | activities: [ctx.first]}, %{})
    assert single.hotel_start.leg.mode == "walking"
    assert single.hotel_end.leg.mode == "driving"
    assert {:ok, _} = Planning.delete_accommodation(ctx.hotel)
    assert HamsterTravel.Planning.ActivityMap.hotel_preferences(ctx.trip.id) == %{}
  end

  test "location and route writes enforce permissions and trip scope", ctx do
    foreign = activity_fixture()
    stranger = user_fixture()

    assert {:error, _} =
             Planning.set_activity_route_mode(
               ctx.trip,
               stranger,
               ctx.first.id,
               ctx.last.id,
               "driving"
             )

    assert {:error, _} =
             Planning.set_activity_route_mode(
               ctx.trip,
               ctx.user,
               ctx.first.id,
               foreign.id,
               "driving"
             )

    assert {:error, _} =
             Planning.set_activity_route_mode(
               ctx.trip,
               ctx.user,
               ctx.first.id,
               ctx.last.id,
               "transit"
             )

    assert {:error, _} =
             Planning.set_activity_map_location(ctx.trip, stranger, ctx.first.id, %{
               "lat" => 0,
               "lon" => 0
             })

    assert {:error, _} =
             Planning.set_activity_map_location(ctx.trip, ctx.user, foreign.id, %{
               "lat" => 0,
               "lon" => 0
             })

    assert {:error, _} =
             Planning.set_activity_map_location(ctx.trip, ctx.user, ctx.first.id, %{
               "lat" => 91,
               "lon" => 0
             })

    {:ok, saved} =
      Planning.set_activity_map_location(ctx.trip, ctx.user, ctx.missing.id, %{
        "lat" => 0,
        "lon" => 0
      })

    assert saved.location.lat == 0
    assert saved.location.address == ctx.missing.location.address
    assert saved.location.location_source == :manual
  end
end
