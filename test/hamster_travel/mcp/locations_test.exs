defmodule HamsterTravel.Mcp.LocationsTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.{Geo, Mcp, Planning}
  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Places.PlaceSuggestion

  defmodule Provider do
    @behaviour HamsterTravel.Places.PlaceSearch

    def available?, do: Application.get_env(:hamster_travel, :places)[:test_available] != false
    def search_places(query, options), do: respond(:full, query, options)
    def suggest_places(query, options), do: respond(:prefix, query, options)
    def suggest_addresses(query, options), do: respond(:address, query, options)
    def place_details(_, _), do: raise("Location snapshots must save without provider details")

    defp respond(operation, query, options) do
      send(
        Application.fetch_env!(:hamster_travel, :places)[:test_pid],
        {operation, query, options}
      )

      case query do
        "No results" ->
          {:ok, []}

        "Error" ->
          {:error, :provider_error}

        "Limited" ->
          {:error, :rate_limited}

        "Partial" when operation == :prefix ->
          {:error, :provider_error}

        "Central station" ->
          place = place(operation, query, options[:purpose])

          {:ok,
           [place, %{place | provider_id: "another-city", address: "Another city", lat: 10.0}]}

        _ ->
          {:ok, [place(operation, query, options[:purpose])]}
      end
    end

    defp place(operation, query, purpose) do
      if operation == :full, do: Process.sleep(25)

      {name, category, codes} = identity(purpose, query)

      %PlaceSuggestion{
        name: name,
        address: "5 Rue de Rivoli, Paris, France",
        lat: 48.86,
        lon: 2.33,
        provider_id: "#{query}-#{operation}",
        category: category,
        kind: if(query == "Broad address", do: "street", else: "amenity"),
        airport_codes: codes
      }
    end

    defp identity(:airport, _query),
      do: {"Berlin Brandenburg Airport", "airport.international", ["BER", "EDDB"]}

    defp identity(purpose, query) do
      categories = %{
        accommodation: "accommodation.hotel",
        train_station: "public_transport.train",
        bus_station: "public_transport.bus",
        ferry_terminal: "public_transport.ferry",
        transfer: "public_transport.train"
      }

      {query, Map.get(categories, purpose, "entertainment.museum"), []}
    end
  end

  setup do
    previous = Application.fetch_env!(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.merge(previous, provider: Provider, test_pid: self())
    )

    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    %{user: user_fixture()}
  end

  test "search returns final deduplicated snapshots, city context and the user's language", %{
    user: user
  } do
    geonames_fixture()
    city = Geo.find_city_by_geonames_id("2950159")

    assert {:ok, %{results: [%{index: 0, places: [place]}]}} =
             Mcp.call(%{user | locale: "ru"}, ["travel:read"], "search_places", %{
               "queries" => [
                 %{"query" => " Louvre ", "purpose" => "activity", "city_id" => city.id}
               ]
             })

    assert place.name == "Louvre"
    assert place.address == "5 Rue de Rivoli, Paris, France"
    assert_public_location(place)
    assert {place.lat, place.lon} == {48.86, 2.33}
    assert_received {:full, "Louvre", options}
    assert_received {:prefix, "Louvre", _}
    assert options[:language] == "ru"
    assert options[:bias] == {city.lat, city.lon}
    assert options[:country_codes] == ["DE"]
    assert options[:city] == "Berlin"
  end

  test "each search purpose returns addresses, precise points and verified airport labels", %{
    user: user
  } do
    purposes = ~w(accommodation airport train_station bus_station ferry_terminal transfer address)

    for purpose <- purposes do
      query = if purpose == "airport", do: "BER", else: "Central #{purpose}"

      assert {:ok, %{results: [%{places: [place]}]}} =
               search(user, [%{"query" => query, "purpose" => purpose}])

      assert place.address != ""
      assert place.lat == 48.86

      if purpose == "airport" do
        assert place.name == "BER — Berlin Brandenburg Airport"
        assert place.airport_codes == ["BER", "EDDB"]
      end
    end
  end

  test "broad address candidates omit coordinates", %{user: user} do
    {:ok, %{results: [%{places: [place]}]}} =
      search(user, [%{"query" => "Broad address", "purpose" => "address"}])

    assert place.address != ""
    refute Map.has_key?(place, :lat)
    refute Map.has_key?(place, :lon)
  end

  test "stations with the same name retain their disambiguating addresses", %{user: user} do
    assert {:ok, %{results: [%{places: [first, second]}]}} =
             search(user, [%{"query" => "Central station", "purpose" => "train_station"}])

    assert first.name == second.name
    refute first.address == second.address
    refute {first.lat, first.lon} == {second.lat, second.lon}
  end

  test "batched searches preserve order and distinguish empty results and failures", %{user: user} do
    queries =
      Enum.map(
        ~w(Error Limited) ++ ["No results", "Partial", "Louvre"],
        &%{"query" => &1, "purpose" => "activity"}
      )

    assert {:ok, %{results: [error, limited, empty, partial, valid]}} = search(user, queries)
    assert error.error.code == "search_error"
    assert limited.error.code == "rate_limited"
    assert empty.places == []
    assert [%{name: "Partial"}] = partial.places
    assert [%{name: "Louvre"}] = valid.places
    assert Enum.map([error, limited, empty, partial, valid], & &1.index) == [0, 1, 2, 3, 4]
  end

  test "unavailable search leaves freeform writes usable", %{user: user} do
    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.put(Application.fetch_env!(:hamster_travel, :places), :test_available, false)
    )

    assert {:ok, %{results: [%{error: %{code: "search_unavailable"}}]}} =
             search(user, [%{"query" => "Louvre", "purpose" => "activity"}])

    assert {:ok, _} = create(user, [activity(%{"address" => "Directions from our host"})])
  end

  test "invalid batches and missing scope fail before searching", %{user: user} do
    query = %{"query" => "Louvre", "purpose" => "activity"}

    for queries <- [
          [],
          List.duplicate(query, 6),
          [Map.put(query, "query", "  ")],
          [query, Map.put(query, "city_id", 2_147_483_647)],
          [Map.put(query, "purpose", "unknown")]
        ] do
      assert {:error, %{code: "invalid_arguments"}} = search(user, queries)
    end

    assert {:error, %{code: "insufficient_scope"}} =
             Mcp.call(user, ["travel:write"], "search_places", %{"queries" => [query]})

    refute_received {:full, _, _}
    refute_received {:prefix, _, _}
  end

  test "tool discovery exposes location values" do
    tools = Jason.encode!(Mcp.tools())

    for field <-
          ~w(provider provider_id location_source location_provider_id location_attribution) do
      refute tools =~ "\"#{field}\""
    end

    refute tools =~ "Geoapify"
  end

  test "search snapshots round trip through activity, hotel and both transfer endpoints", %{
    user: user
  } do
    geonames_fixture()
    city = Geo.find_city_by_geonames_id("2950159")

    {:ok, %{results: [%{places: [place]}]}} =
      search(user, [%{"query" => "Louvre", "purpose" => "activity"}])

    location = place |> Map.take(~w(address lat lon)a) |> stringify()
    endpoint = Map.delete(location, "address")

    assert {:ok, saved} =
             create(user, [
               activity(%{"location" => location}),
               hotel(location),
               transfer(city.id, endpoint)
             ])

    trip = Planning.get_trip!(saved.trip_id)
    assert hd(trip.activities).name == "My custom activity"
    assert hd(trip.activities).location.address == place.address
    assert hd(trip.accommodations).location.lat == place.lat
    assert is_nil(hd(trip.transfers).departure_location.location_provider_id)
    assert hd(trip.transfers).arrival_location.location_source == :manual
    assert is_nil(hd(trip.transfers).arrival_location.address)
    assert is_nil(hd(trip.activities).location.location_attribution)

    {:ok, read} = Mcp.call(user, ["travel:read"], "get_trip", %{"trip_id" => saved.trip_id})
    assert hd(read.activities.items).lat == place.lat
    assert_public_location(hd(read.activities.items))
    assert_public_location(hd(read.accommodations.items))
    assert_public_location(hd(read.transfers.items).arrival_location)
    assert hd(read.transfers.items).arrival_location.lon == place.lon
  end

  test "location replacement clears stale metadata and null clears the association", %{user: user} do
    {:ok, saved} = create(user, [activity(%{"location" => geo_location()})])
    id = hd(saved.results).id
    saved = add_provenance(saved, id)

    {:ok, preserved} =
      update(user, saved, id, %{"name" => "Renamed", "location" => geo_location()})

    assert Planning.get_activity!(id).location.location_provider_id == "selected-place"
    assert preserved.revision != saved.revision

    {:ok, replaced} = update(user, preserved, id, %{"location" => %{"lat" => 35, "lon" => 139}})
    location = Planning.get_activity!(id).location
    assert location.location_source == :manual
    assert is_nil(location.address)
    assert is_nil(location.location_provider_id)
    assert is_nil(location.location_attribution)

    {:ok, addressed} =
      update(user, replaced, id, %{"location" => %{"address" => "A new address"}})

    location = Planning.get_activity!(id).location
    assert location.address == "A new address"
    assert is_nil(location.lat)

    assert {:ok, _} = update(user, addressed, id, %{"location" => nil})
    assert is_nil(Planning.get_activity!(id).location)
    assert Planning.get_activity!(id).name == "Renamed"
  end

  test "legacy address changes clear stale points and names/prose survive location attachment", %{
    user: user
  } do
    {:ok, saved} =
      create(user, [activity(%{"description" => "Family advice", "location" => geo_location()})])

    id = hd(saved.results).id
    {:ok, addressed} = update(user, saved, id, %{"address" => "Meet at reception"})
    assert is_nil(Planning.get_activity!(id).location.lat)

    {:ok, _} = update(user, addressed, id, %{"location" => geo_location()})
    activity = Planning.get_activity!(id)
    assert activity.name == "My custom activity"
    assert activity.description =~ "Family advice"
  end

  test "trip reads hide provenance while revisions continue to cover it", %{user: user} do
    {:ok, saved} = create(user, [activity(%{"location" => geo_location()})])
    id = hd(saved.results).id
    {:ok, before} = Mcp.call(user, ["travel:read"], "get_trip", %{"trip_id" => saved.trip_id})
    updated = add_provenance(saved, id)
    {:ok, after_read} = Mcp.call(user, ["travel:read"], "get_trip", %{"trip_id" => saved.trip_id})

    assert before.activities == after_read.activities
    assert after_read.revision == updated.revision
    refute saved.revision == updated.revision
    assert_public_location(hd(after_read.activities.items))
    refute Jason.encode!(after_read) =~ "geoapify"
    assert Planning.get_activity!(id).location.location_provider_id == "selected-place"
  end

  test "invalid location snapshots fail atomically with bounded schemas", %{user: user} do
    for location <- [
          %{},
          %{"lat" => 10},
          %{"lon" => 10},
          %{"lat" => 91, "lon" => 0},
          %{"lat" => 0, "lon" => -181},
          %{"lat" => "48.86", "lon" => 2.33},
          %{"lat" => nil, "lon" => nil},
          %{"lat" => 0, "lon" => 0, "provider_id" => "fake"},
          %{"lat" => 0, "lon" => 0, "provider" => "geoapify"},
          %{"lat" => 0, "lon" => 0, "provider" => "geoapify", "provider_id" => " "},
          %{"lat" => 0, "lon" => 0, "provider" => "geoapify", "provider_id" => "selected"},
          Map.put(geo_location(), "location_provider_id", "selected"),
          Map.put(geo_location(), "location_attribution", %{"provider" => "geoapify"}),
          Map.put(geo_location(), "location_source", "geoapify_place")
        ] do
      assert {:error, %{code: "invalid_arguments"}} =
               create(user, [activity(%{}), activity(%{"location" => location})])
    end

    assert {:error, %{code: "invalid_arguments", index: 0, path: "location"}} =
             create(user, [activity(%{"address" => "Conflicting", "location" => geo_location()})])

    assert {:ok, %{trips: []}} = Mcp.call(user, ["travel:read"], "search_trips", %{})
  end

  test "transfer endpoint edits preserve the other point and invalidate changed names", %{
    user: user
  } do
    geonames_fixture()
    city = Geo.find_city_by_geonames_id("2950159")
    endpoint = Map.delete(geo_location(), "address")
    {:ok, saved} = create(user, [transfer(city.id, endpoint)])
    id = hd(saved.results).id
    item = %{"type" => "transfer", "id" => id, "data" => %{"departure_station" => "Custom stop"}}
    {:ok, changed} = patch(user, saved, [item])
    trip = Planning.get_trip!(saved.trip_id)
    assert is_nil(hd(trip.transfers).departure_location)
    assert hd(trip.transfers).arrival_location.lat == 48.86

    item = put_in(item["data"], %{"arrival_location" => nil})
    assert {:ok, _} = patch(user, changed, [item])
    assert is_nil(hd(Planning.get_trip!(saved.trip_id).transfers).arrival_location)

    assert {:error, %{code: "invalid_arguments"}} =
             create(user, [transfer(city.id, geo_location())])
  end

  test "location writes retain revision checks, previews and idempotent retries", %{user: user} do
    {:ok, saved} = create(user, [activity(%{})])
    id = hd(saved.results).id
    item = %{"type" => "activity", "id" => id, "data" => %{"location" => geo_location()}}
    args = edit(saved, [item])

    assert {:ok, %{dry_run: true}} =
             Mcp.call(user, ["travel:write"], "update_trip", Map.put(args, "dry_run", true))

    assert is_nil(Planning.get_activity!(id).location)

    assert {:ok, written} = Mcp.call(user, ["travel:write"], "update_trip", args)
    assert {:ok, replayed} = Mcp.call(user, ["travel:write"], "update_trip", args)
    assert stringify(written) == replayed
    assert {:error, %{code: "revision_conflict"}} = patch(user, saved, [item])
    assert Records.revision(Planning.get_trip!(saved.trip_id)) == written.revision
  end

  defp search(user, queries),
    do: Mcp.call(user, ["travel:read"], "search_places", %{"queries" => queries})

  defp geo_location,
    do: %{
      "address" => "Paris, France",
      "lat" => 48.86,
      "lon" => 2.33
    }

  defp add_provenance(saved, id) do
    {:ok, _} =
      Planning.update_activity(Planning.get_activity!(id), %{
        "location" => %{
          "location_source" => "geoapify_place",
          "location_provider_id" => "selected-place",
          "location_attribution" => %{"provider" => "geoapify", "source" => "OpenStreetMap"}
        }
      })

    %{saved | revision: Records.revision(Planning.get_trip!(saved.trip_id))}
  end

  defp assert_public_location(location) do
    for field <-
          ~w(provider provider_id location_source location_provider_id location_attribution)a,
        do: refute(Map.has_key?(location, field))
  end

  defp activity(attrs),
    do: %{
      "type" => "activity",
      "data" => Map.merge(%{"name" => "My custom activity", "day_index" => 0}, attrs)
    }

  defp hotel(location),
    do: %{
      "type" => "accommodation",
      "data" => %{"name" => "Our hotel", "start_day" => 0, "end_day" => 1, "location" => location}
    }

  defp transfer(city, location),
    do: %{
      "type" => "transfer",
      "data" => %{
        "transport_mode" => "flight",
        "day_index" => 0,
        "departure_city_id" => city,
        "arrival_city_id" => city,
        "departure_time" => "09:00",
        "arrival_time" => "10:00",
        "departure_station" => "BER — Berlin Brandenburg Airport",
        "arrival_station" => "Custom arrival",
        "departure_location" => location,
        "arrival_location" => location
      }
    }

  defp create(user, items),
    do:
      Mcp.call(user, ["travel:write"], "create_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip" => %{"name" => "Located trip", "duration" => 3},
        "items" => items
      })

  defp edit(saved, items),
    do: %{
      "request_id" => Ecto.UUID.generate(),
      "trip_id" => saved.trip_id,
      "expected_revision" => saved.revision,
      "items" => items
    }

  defp patch(user, saved, items),
    do: Mcp.call(user, ["travel:write"], "update_trip", edit(saved, items))

  defp update(user, saved, id, data),
    do: patch(user, saved, [%{"type" => "activity", "id" => id, "data" => data}])

  defp stringify(value), do: value |> Jason.encode!() |> Jason.decode!()
end
