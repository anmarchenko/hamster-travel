defmodule HamsterTravel.Planning.ActivityMap do
  @moduledoc false
  import Ecto.Query

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning

  alias HamsterTravel.Planning.{
    ActivityRoutePreference,
    HotelRoutePreference,
    MapPlace,
    Policy,
    PubSub
  }

  alias HamsterTravel.Repo

  @colors ~w(#7c3aed #2563eb #0f766e #b45309 #c2410c #4338ca #0369a1 #4d7c0f)

  def build(trip, params) do
    cities = cities(trip)
    state = state(trip, params, cities)
    state = if params[:compact], do: %{state | scope: "day"}, else: state
    days = days(trip, state)
    preferences = preferences(trip.id)
    activities = Planning.activities_for_day(state.day, trip.activities)
    activity_legs = legs(activities, preferences)

    {hotel_start, hotel_end} =
      hotel_endpoints(
        hotels_for_day(trip, state.day),
        activities,
        state.day,
        hotel_preferences(trip.id)
      )

    route_legs =
      endpoint_legs(hotel_start) ++ activity_legs ++ endpoint_legs(hotel_end)

    pins =
      activity_pins(trip, days) ++
        hotel_pins(trip, days, state) ++ station_pins(trip, state, cities) ++ bookmark_pins(trip)

    %{
      scope: state.scope,
      city_id: state.city_id,
      day: state.day,
      days: days,
      sidebar_days:
        if(state.scope == "city", do: days, else: Enum.to_list(0..(trip.duration - 1))),
      cities: cities,
      activities: activities,
      pins: pins,
      legs: route_legs,
      activity_legs: activity_legs,
      hotel_start: hotel_start,
      hotel_end: hotel_end,
      color: color(state.day),
      fit_key:
        Enum.join([state.scope, state.city_id, if(state.scope == "day", do: state.day)], ":")
    }
  end

  defp state(trip, params, cities) do
    scope = if params["scope"] in ~w(all city day), do: params["scope"], else: "all"
    city = Enum.find(cities, &(&1.id == integer(params["city_id"]))) || List.first(cities)
    scope = if scope == "city" && is_nil(city), do: "all", else: scope
    day = min(max(integer(params["day"]) - 1, 0), trip.duration - 1)
    state = %{scope: scope, city_id: city && city.id, day: day}
    days = days(trip, state)
    if scope == "city" && day not in days, do: %{state | day: hd(days)}, else: state
  end

  defp cities(trip) do
    trip.destinations
    |> Enum.filter(&(&1.start_day < trip.duration && &1.end_day >= 0))
    |> Enum.map(
      &%{id: &1.city_id, name: Geo.city_name(&1.city), lat: &1.city.lat, lon: &1.city.lon}
    )
    |> Enum.uniq_by(& &1.id)
  end

  defp days(_trip, %{scope: "day", day: day}), do: [day]

  defp days(trip, %{scope: "city", city_id: city_id}) do
    trip.destinations
    |> Enum.filter(&(&1.city_id == city_id))
    |> Enum.flat_map(&Enum.to_list(max(0, &1.start_day)..min(trip.duration - 1, &1.end_day)//1))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp days(trip, _state), do: Enum.to_list(0..(trip.duration - 1))

  defp activity_pins(trip, days) do
    Enum.flat_map(days, fn day ->
      Planning.activities_for_day(day, trip.activities)
      |> Enum.with_index(1)
      |> Enum.filter(fn {activity, _} -> located?(activity.location) end)
      |> Enum.map(fn {activity, number} ->
        Map.merge(point(activity.location), %{
          id: "activity-#{activity.id}",
          entity_id: activity.id,
          kind: "activity",
          name: activity.name,
          address: activity.location.address,
          day: day,
          number: number,
          color: color(day)
        })
      end)
    end)
  end

  defp hotel_pins(trip, days, state) do
    days
    |> Enum.flat_map(&hotels_for_day(trip, &1))
    |> Enum.uniq_by(& &1.id)
    |> Enum.filter(&located?(&1.location))
    |> Enum.map(fn hotel ->
      Map.merge(point(hotel.location), %{
        id: "hotel-#{hotel.id}",
        entity_id: hotel.id,
        kind: "hotel",
        name: hotel.name,
        address: hotel.location.address,
        color: "#be185d",
        start_day: hotel.start_day,
        checkout_day: hotel.end_day + 1,
        scope: state.scope
      })
    end)
  end

  defp station_pins(_trip, %{scope: "day"}, _cities), do: []

  defp station_pins(trip, state, cities) do
    destination_city_ids = MapSet.new(cities, & &1.id)

    trip.transfers
    |> Enum.filter(&(&1.day_index >= 0 && &1.day_index < trip.duration))
    |> Enum.flat_map(fn transfer ->
      for endpoint <- [:departure, :arrival],
          location = Map.get(transfer, :"#{endpoint}_location"),
          city_id = Map.get(transfer, :"#{endpoint}_city_id"),
          located?(location),
          MapSet.member?(destination_city_ids, city_id),
          state.scope == "all" || city_id == state.city_id do
        city = Geo.city_name(Map.get(transfer, :"#{endpoint}_city"))

        Map.merge(point(location), %{
          id: "station-#{transfer.id}-#{endpoint}",
          entity_id: transfer.id,
          kind: "station",
          name: Map.get(transfer, :"#{endpoint}_station") || city,
          city: city,
          day: transfer.day_index,
          color: "#334155"
        })
      end
    end)
    |> Enum.uniq_by(&{&1.name, &1.lat, &1.lon})
  end

  defp legs(activities, preferences) do
    activities
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [from, to] ->
      %{
        id: "#{from.id}-#{to.id}",
        kind: :activity,
        from_id: from.id,
        to_id: to.id,
        from: route_point(from.location),
        to: route_point(to.location),
        mode: Map.get(preferences, {from.id, to.id}, "walking")
      }
    end)
  end

  defp hotel_endpoints(_hotels, [], _day, _preferences), do: {nil, nil}

  defp hotel_endpoints(hotels, activities, day, preferences) do
    hotel = Enum.max_by(hotels, &{&1.end_day >= day, &1.start_day, &1.id}, fn -> nil end)

    {
      hotel_endpoint(hotel, hd(activities), :start, preferences),
      hotel_endpoint(hotel, List.last(activities), :end, preferences)
    }
  end

  defp hotels_for_day(trip, day) do
    Enum.filter(trip.accommodations, fn hotel ->
      (hotel.start_day <= day && hotel.end_day >= day) ||
        (hotel.end_day + 1 == day && same_destination?(trip.destinations, day - 1, day))
    end)
  end

  defp same_destination?(destinations, previous_day, day) do
    previous = destination_city_ids(destinations, previous_day)
    current = destination_city_ids(destinations, day)

    MapSet.size(previous) == 0 || MapSet.size(current) == 0 ||
      !MapSet.disjoint?(previous, current)
  end

  defp destination_city_ids(destinations, day) do
    destinations
    |> Enum.filter(&(&1.start_day <= day && &1.end_day >= day))
    |> MapSet.new(& &1.city_id)
  end

  defp hotel_endpoint(nil, _activity, _direction, _preferences), do: nil

  defp hotel_endpoint(hotel, activity, direction, preferences) do
    {from, to, id} =
      if direction == :start do
        {hotel.location, activity.location, "hotel-#{hotel.id}-activity-#{activity.id}"}
      else
        {activity.location, hotel.location, "activity-#{activity.id}-hotel-#{hotel.id}"}
      end

    %{
      hotel: hotel,
      leg: %{
        id: id,
        kind: :hotel,
        hotel_id: hotel.id,
        activity_id: activity.id,
        direction: to_string(direction),
        from: route_point(from),
        to: route_point(to),
        mode: Map.get(preferences, {hotel.id, activity.id, to_string(direction)}, "walking")
      }
    }
  end

  defp endpoint_legs(nil), do: []
  defp endpoint_legs(endpoint), do: [endpoint.leg]
  defp route_point(location), do: if(located?(location), do: point(location))

  defp point(location), do: Map.take(location, [:lat, :lon])
  defp located?(%{lat: lat, lon: lon}), do: is_number(lat) && is_number(lon)
  defp located?(_), do: false
  defp color(day) when day < length(@colors), do: Enum.at(@colors, day)
  defp color(day), do: "hsl(#{rem(day * 137, 360)}, 65%, 42%)"
  defp integer(value) when is_integer(value), do: value

  defp integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} -> n
      _ -> 0
    end
  end

  defp integer(_), do: 0

  def preferences(trip_id) do
    ActivityRoutePreference
    |> where([p], p.trip_id == ^trip_id)
    |> Repo.all()
    |> Map.new(&{{&1.from_activity_id, &1.to_activity_id}, &1.mode})
  end

  def hotel_preferences(trip_id) do
    HotelRoutePreference
    |> where([p], p.trip_id == ^trip_id)
    |> Repo.all()
    |> Map.new(&{{&1.accommodation_id, &1.activity_id, &1.direction}, &1.mode})
  end

  def set_hotel_mode(trip, user, hotel_id, activity_id, direction, mode) do
    trip = Planning.get_trip!(trip.id)

    with true <- Policy.authorized?(:edit, trip, user),
         true <- Enum.any?(trip.accommodations, &(&1.id == hotel_id)),
         true <- Enum.any?(trip.activities, &(&1.id == activity_id)),
         true <- direction in ~w(start end) && mode in ~w(walking driving) do
      %HotelRoutePreference{}
      |> HotelRoutePreference.changeset(%{
        trip_id: trip.id,
        accommodation_id: hotel_id,
        activity_id: activity_id,
        direction: direction,
        mode: mode
      })
      |> Repo.insert(
        on_conflict: [set: [mode: mode]],
        conflict_target: [:trip_id, :accommodation_id, :activity_id, :direction]
      )
      |> PubSub.broadcast([:activity_route, :updated], trip.id)
    else
      _ -> {:error, :invalid_route}
    end
  end

  def set_mode(trip, user, from_id, to_id, mode) do
    trip = Planning.get_trip!(trip.id)

    with true <- Policy.authorized?(:edit, trip, user),
         true <- Enum.any?(trip.activities, &(&1.id == from_id)),
         true <- Enum.any?(trip.activities, &(&1.id == to_id)),
         true <- from_id != to_id && mode in ~w(walking driving) do
      %ActivityRoutePreference{}
      |> ActivityRoutePreference.changeset(%{
        trip_id: trip.id,
        from_activity_id: from_id,
        to_activity_id: to_id,
        mode: mode
      })
      |> Repo.insert(
        on_conflict: [set: [mode: mode]],
        conflict_target: [:trip_id, :from_activity_id, :to_activity_id]
      )
      |> PubSub.broadcast([:activity_route, :updated], trip.id)
    else
      _ -> {:error, :invalid_route}
    end
  end

  def set_location(trip, user, activity_id, attrs) do
    trip = Planning.get_trip!(trip.id)

    with true <- Policy.authorized?(:edit, trip, user),
         activity when not is_nil(activity) <- Enum.find(trip.activities, &(&1.id == activity_id)) do
      location = %{
        "lat" => attrs["lat"],
        "lon" => attrs["lon"],
        "location_source" => "manual",
        "location_provider_id" => nil,
        "location_attribution" => nil
      }

      location =
        if activity.location,
          do: Map.put(location, "address", activity.location.address),
          else: location

      Planning.update_activity(activity, %{"location" => location})
    else
      _ -> {:error, :unauthorized}
    end
  end

  def add_activity(trip, user, day, place) do
    trip = Planning.get_trip!(trip.id)

    with true <- Policy.authorized?(:edit, trip, user),
         true <- is_integer(day) && day >= 0 && day < trip.duration,
         {:ok, attrs} <- MapPlace.params(place) do
      activities = Planning.activities_for_day(day, trip.activities)
      existing = Enum.find(activities, &MapPlace.same_place?(&1, attrs))

      if existing do
        {:ok, existing}
      else
        Planning.create_activity(trip, Map.merge(attrs, %{"day_index" => day, "priority" => 2}))
      end
    else
      _ -> {:error, :invalid_place}
    end
  end

  defp bookmark_pins(trip) do
    trip.bookmarked_places
    |> Enum.filter(&located?(&1.location))
    |> Enum.map(fn place ->
      Map.merge(point(place.location), %{
        id: "bookmark-#{place.id}",
        entity_id: place.id,
        kind: "bookmark",
        name: place.name,
        address: place.location.address,
        description: place.description,
        color: "#a16207"
      })
    end)
  end
end
