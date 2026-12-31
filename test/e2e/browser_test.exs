defmodule HamsterTravelWeb.BrowserTest do
  use HamsterTravelWeb.ConnCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Mcp
  alias HamsterTravel.Planning
  alias HamsterTravelWeb.Endpoint

  @moduletag :e2e
  @moduletag timeout: 150_000
  @moduletag capture_log: true

  defmodule Server do
    @behaviour Plug

    @impl Plug
    def init(upload_root) do
      Plug.Static.init(at: "/uploads", from: Path.join(upload_root, "uploads"))
    end

    @impl Plug
    def call(conn, static_options) do
      case Plug.Static.call(conn, static_options) do
        %Plug.Conn{halted: true} = conn -> conn
        conn -> Endpoint.call(conn, [])
      end
    end
  end

  defmodule PlaceSearch do
    @behaviour HamsterTravel.Places.PlaceSearch

    def available?, do: true

    def nearby_places(["parks"], _, _), do: {:error, :provider_error}

    def nearby_places(categories, bounds, _) do
      Process.sleep(200)

      places = [
        {"restaurants", "River bistro", "catering.restaurant", 53.549, 9.985},
        {"groceries", "Harbour market", "commercial.supermarket", 53.546, 9.995},
        {"cafes", "Coffee house", "catering.cafe", 53.548, 9.98},
        {"sights", "Harbour lookout", "tourism.attraction.viewpoint", 53.545, 9.99},
        {"museums", "City museum", "entertainment.museum", 53.548, 9.993}
      ]

      {:ok,
       for {group, name, category, lat, lon} <- places,
           group in categories,
           lat >= bounds.south,
           lat <= bounds.north,
           lon >= bounds.west,
           lon <= bounds.east do
         %HamsterTravel.Places.PlaceSuggestion{
           name: name,
           address: "Harbour street, Hamburg",
           lat: lat,
           lon: lon,
           category: category,
           provider_id: "nearby-#{group}"
         }
       end}
    end

    def map_place_details(_, _) do
      Process.sleep(150)

      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         name: "Map cafe",
         address: "Fetched cafe street, Hamburg",
         provider_id: "browser-map-cafe",
         website: "https://cafe.example/",
         opening_hours: "Mo-Fr 09:00-18:00",
         introduction: "A cafe by the harbour.",
         wikipedia_url: "https://en.wikipedia.org/wiki/Cafe"
       }}
    end

    def place_details("nearby-" <> _, _) do
      Process.sleep(100)

      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         website: "https://harbour.example/",
         opening_hours: "Mo-Su 08:00-20:00"
       }}
    end

    def place_details("browser-gallery", _) do
      Process.sleep(150)

      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         website: "https://gallery.example/",
         opening_hours: "Mo-Fr 09:00-18:00"
       }}
    end

    def place_details("browser-hotel", _) do
      Process.sleep(350)

      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         website: "https://hotel.example.com/",
         opening_hours: "24/7"
       }}
    end

    def place_details("browser-japan", _) do
      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         name: "Universal Studios Japan",
         website: "https://www.usj.co.jp/"
       }}
    end

    def place_details(_, _) do
      Process.sleep(350)

      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         website: "https://www.louvre.fr/",
         opening_hours: "Mo,We-Su 09:00-18:00; Tu off",
         introduction: "The Louvre is a museum in Paris.",
         wikipedia_url: "https://en.wikipedia.org/wiki/Louvre"
       }}
    end

    def search_places("Louvre collection", _) do
      Process.sleep(650)
      {:ok, [%{place() | name: "Louvre Collection", provider_id: "popular", importance: 1.0}]}
    end

    def search_places("Louvre exhibitions", _),
      do: {:ok, [%{place() | name: "Louvre Exhibitions", provider_id: "full", importance: 1.0}]}

    def search_places(query, options), do: suggest_places(query, options)

    def suggest_places(query, options)
        when query in [
               "BER",
               "FRA",
               "Berlin Hbf",
               "Frankfurt Hbf",
               "Berlin ZOB",
               "Ferry terminal",
               "Port terminal"
             ] do
      {name, category} =
        case options[:purpose] do
          :airport ->
            {if(query == "BER", do: "Berlin Brandenburg Airport", else: "Frankfurt Airport"),
             "airport.international"}

          :train_station ->
            {query <> " station", "public_transport.train"}

          :bus_station ->
            {"Berlin Central Bus Station", "public_transport.bus"}

          :ferry_terminal ->
            if query == "Port terminal",
              do: {"City Harbour", "maritime.marina"},
              else: {"City Ferry Terminal", "public_transport.ferry"}
        end

      {:ok,
       [
         %{
           place()
           | name: name,
             address: "NEVER DISPLAY THIS ADDRESS",
             category: category,
             provider_id: query,
             aliases: [query],
             airport_codes: if(options[:purpose] == :airport, do: [query], else: [])
         }
       ]}
    end

    def suggest_places("Map gallery", _) do
      Process.sleep(150)

      {:ok,
       [
         %HamsterTravel.Places.PlaceSuggestion{
           name: "Map gallery",
           address: "Gallery street, Hamburg",
           lat: 53.547,
           lon: 9.99,
           provider_id: "browser-gallery",
           category: "entertainment.museum"
         }
       ]}
    end

    def suggest_places("Louvre exhibitions", _) do
      Process.sleep(650)
      {:ok, [place()]}
    end

    def suggest_places("Elsewhere", options) do
      if options[:country_codes] == [],
        do: {:ok, [%{place() | name: "Elsewhere Museum", provider_id: "elsewhere"}]},
        else: {:ok, []}
    end

    def suggest_places("Hotel Grand Bach Kyoto Select", _) do
      correct = %HamsterTravel.Places.PlaceSuggestion{
        name: "Hotel Grand Bach Kyoto",
        address: "Kyoto, Japan",
        lat: 35.00363,
        lon: 135.76582,
        kind: "amenity",
        provider_id: "browser-grand-bach",
        confidence: 0.8
      }

      alternatives =
        for index <- 1..6 do
          %{
            correct
            | name: "Other Grand Hotel #{index}",
              category: "accommodation.hotel",
              provider_id: "browser-other-grand-#{index}",
              confidence: 0.0
          }
        end

      {:ok, alternatives ++ [correct]}
    end

    def suggest_places("Hilton", _) do
      {:ok, [hotel(), %{place() | name: "Cafe Hilton", importance: 1.0}]}
    end

    def suggest_places("error", _), do: {:error, :provider_error}

    def suggest_places("Original name", _),
      do: {:ok, [%{place() | name: "ユニバーサル・スタジオ・ジャパン", provider_id: "browser-original"}]}

    def suggest_places("Louvre Museum", _) do
      excluded =
        Enum.map(~w(accommodation.hotel public_transport.train airport.terminal), fn category ->
          %{
            place()
            | name: "Excluded #{category}",
              category: category,
              provider_id: category,
              importance: 1.0
          }
        end)

      {:ok, excluded ++ [place()]}
    end

    def suggest_places("Only hotels", _),
      do: {:ok, [%{place() | name: "Hilton Tokyo", category: "accommodation.hotel"}]}

    def suggest_places("Universal Studios Japan", _),
      do:
        {:ok,
         [
           %{
             place()
             | name: "Universal Studios Japan",
               provider_id: "browser-japan",
               category: "entertainment.theme_park",
               address_details: "此花区第2013-01号線, Konohana Ward, Osaka, Japan"
           }
         ]}

    def suggest_places("Don Quijote Dotonbori", _),
      do:
        {:ok,
         [
           %{
             place()
             | name: "Don Quijote",
               provider_id: "browser-donki",
               category: "commercial.discount_store",
               address_details: "北辰橋筋, Chūō Ward, Osaka, Japan"
           }
         ]}

    def suggest_places("Museum", _) do
      {:ok,
       [
         place(),
         %{place() | name: "Second place", provider_id: "second"},
         %{place() | name: "Third place", provider_id: "third"}
       ]}
    end

    def suggest_places(_, _), do: {:ok, [place()]}
    def suggest_addresses("6-6-2", _), do: {:ok, [%{hotel() | kind: "building"}]}
    def suggest_addresses("missing address", _), do: {:ok, []}
    def suggest_addresses(_, _), do: {:ok, [%{place() | kind: "building"}]}

    defp hotel do
      %HamsterTravel.Places.PlaceSuggestion{
        name: "Hilton Tokyo",
        address: "6-6-2 Nishi-Shinjuku, Tokyo",
        lat: 35.692,
        lon: 139.691,
        kind: "amenity",
        provider_id: "browser-hotel",
        category: "accommodation.hotel",
        address_details: "Nishi-Shinjuku, Tokyo, Japan"
      }
    end

    defp place do
      %HamsterTravel.Places.PlaceSuggestion{
        name: "Louvre Museum",
        address: "5 Rue de Rivoli, Paris",
        lat: 48.86,
        lon: 2.33,
        kind: "amenity",
        provider_id: "browser-museum",
        category: "entertainment.museum",
        address_details: "Paris, France"
      }
    end
  end

  test "Chromium place and address inputs with a mocked provider" do
    user = user_fixture()
    trip = trip_fixture(user, %{name: "Places E2E"})
    geonames_fixture()
    country = country_fixture()
    region = region_fixture(country)
    city = city_fixture(country, region)
    {:ok, _} = Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 2})
    places = Application.get_env(:hamster_travel, :places)
    put_test_env(:hamster_travel, :places, Keyword.put(places, :provider, PlaceSearch))
    base_url = start_browser_server!()

    {output, status} =
      System.cmd(
        "npm",
        ["test", "--", "places.spec.cjs", "hotels.spec.cjs", "transfers.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_PLACES_TRIP", trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
    hotels = Planning.list_accommodations(trip)
    assert length(hotels) == 4
    assert Enum.count(hotels, &is_nil(&1.location)) == 1
    guesthouse = Enum.find(hotels, &(&1.name == "Free-text guesthouse"))
    assert guesthouse.location.address == "Our host will send directions"
    assert is_nil(guesthouse.location.lat)

    assert Enum.any?(
             hotels,
             &(&1.name == "Our hotel room - confirmed" && &1.location.lat == 35.692 &&
                 &1.note =~ "Late arrival: updated family room." &&
                 &1.expense.price == Money.new(:EUR, "275"))
           )

    transfers = Planning.list_transfers(trip)
    assert length(transfers) == 4
    flight = Enum.find(transfers, &(&1.transport_mode == "flight"))
    assert flight.departure_station == "BER — Berlin Brandenburg Airport"
    assert flight.departure_location.location_provider_id == "BER"
    assert is_nil(flight.departure_location.address)
    assert flight.arrival_station == "Meet at terminal 2"
    assert is_nil(flight.arrival_location)
    assert flight.note =~ "Flight booking updated"
    assert flight.expense.price == Money.new(:EUR, "150")
    assert DateTime.to_date(flight.departure_time) == ~D[1970-01-02]
    train = Enum.find(transfers, &(&1.transport_mode == "train"))
    assert train.departure_location.location_provider_id == "Berlin Hbf"
    assert train.arrival_location.location_provider_id == "Frankfurt Hbf"
    bus = Enum.find(transfers, &(&1.transport_mode == "bus"))

    assert bus.departure_station ==
             "Our bus meeting point, 7-13 Souemoncho, Chuo Ward, Osaka, 542-0084, Japan"

    assert bus.arrival_station == "Platform 8"
    assert is_nil(bus.departure_location)
    assert is_nil(bus.arrival_location)
    ferry = Enum.find(transfers, &(&1.transport_mode == "boat"))
    assert ferry.departure_location.location_provider_id == "Ferry terminal"
    assert ferry.arrival_station == "West Harbour, Passenger Terminal 2, Dock 3"
    assert is_nil(ferry.arrival_location)

    activities = Planning.list_activities(trip)
    enriched = Enum.find(activities, &(&1.name == "Enriched visit"))
    assert enriched.description =~ "The Louvre is a museum in Paris."
    assert enriched.description =~ "Opening hours"
    assert enriched.link == "https://www.louvre.fr/"
    walk = Enum.find(activities, &(&1.name == "Family walk"))
    assert walk.location.address == "Meet at the main entrance"
    assert is_nil(walk.location.lat)
    [place, address, free_text] = Enum.reject(activities, &(&1.id in [enriched.id, walk.id]))
    assert place.name == "Family museum visit"
    assert place.location.location_source == :geoapify_place
    assert place.location.lat == 48.86
    assert place.description =~ "Tickets booked for the morning."
    assert place.expense.price == Money.new(:EUR, "55")
    assert address.name == "Picnic"
    assert address.location.location_source == :geoapify_address
    assert free_text.name == "Beach afternoon"
    assert is_nil(free_text.location)
  end

  test "Chromium displays and edits MCP location snapshots" do
    user = user_fixture()
    geonames_fixture()
    city = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    places = Application.fetch_env!(:hamster_travel, :places)
    put_test_env(:hamster_travel, :places, Keyword.put(places, :provider, PlaceSearch))

    {:ok, %{results: results}} =
      Mcp.call(user, ["travel:read"], "search_places", %{
        "queries" => [
          %{"query" => "Louvre Museum", "purpose" => "activity"},
          %{"query" => "Hilton", "purpose" => "accommodation"},
          %{"query" => "BER", "purpose" => "airport"},
          %{"query" => "FRA", "purpose" => "airport"}
        ]
      })

    [museum, hotel, departure, arrival] = Enum.map(results, &hd(&1.places))

    {:ok, saved} =
      Mcp.call(user, ["travel:write"], "create_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip" => %{"name" => "MCP Locations E2E", "duration" => 3},
        "items" => [
          %{
            "type" => "activity",
            "data" => %{
              "name" => "MCP museum",
              "day_index" => 0,
              "description" => "Bring the family tickets.",
              "location" => location_snapshot(museum)
            }
          },
          %{
            "type" => "bookmarked_place",
            "data" => %{
              "name" => "MCP bookmark",
              "description" => "Open 09:00–18:00.\nA < B & C. Visit the quiet garden.",
              "location" => location_snapshot(museum)
            }
          },
          %{
            "type" => "accommodation",
            "data" => %{
              "name" => "MCP hotel",
              "start_day" => 0,
              "end_day" => 2,
              "location" => location_snapshot(hotel)
            }
          },
          %{
            "type" => "transfer",
            "data" => %{
              "transport_mode" => "flight",
              "day_index" => 0,
              "departure_city_id" => city.id,
              "arrival_city_id" => city.id,
              "departure_time" => "09:15",
              "arrival_time" => "10:25",
              "departure_station" => departure.name,
              "arrival_station" => arrival.name,
              "departure_location" => location_snapshot(departure, false),
              "arrival_location" => location_snapshot(arrival, false)
            }
          }
        ]
      })

    trip = Planning.get_trip!(saved.trip_id)
    base_url = start_browser_server!()

    {output, status} =
      System.cmd("npm", ["test", "--", "mcp_locations.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_MCP_TRIP", trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
    trip = Planning.get_trip!(trip.id)
    assert hd(trip.bookmarked_places).name == "MCP bookmark edited"

    assert hd(trip.bookmarked_places).description ==
             "Open 09:00–18:00.\nA < B & C. Visit the quiet garden."

    assert hd(trip.bookmarked_places).location.lat == museum.lat
    assert length(trip.activities) == 1
    assert hd(trip.activities).name == "MCP museum edited"
    assert hd(trip.activities).location.lat == museum.lat
    assert hd(trip.activities).location.location_source == :manual
    assert hd(trip.accommodations).name == "MCP hotel edited"
    assert hd(trip.accommodations).location.lat == hotel.lat
    assert {hd(trip.accommodations).start_day, hd(trip.accommodations).end_day} == {0, 1}
    assert hd(trip.transfers).carrier == "MCP edited carrier"
    assert hd(trip.transfers).departure_location.lat == departure.lat
    assert hd(trip.transfers).arrival_location.lon == arrival.lon
  end

  test "Chromium map planning with optional locations and saved routes" do
    user = user_fixture()
    reader = user_fixture()
    trip = trip_fixture(user, %{name: "Map planning E2E"})
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")
    {:ok, _} = Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})
    {:ok, _} = Planning.create_destination(trip, %{city_id: hamburg.id, start_day: 2, end_day: 2})

    for {name, day, location} <- [
          {"Museum Island", 0, %{lat: 52.516, lon: 13.402, address: "Museum Island, Berlin"}},
          {"Brandenburg Gate", 0, %{lat: 52.5163, lon: 13.3777}},
          {"Family walk", 0, nil},
          {"Tiergarten", 1, %{lat: 52.5145, lon: 13.3501}},
          {"Harbour", 2, %{lat: 53.544, lon: 9.967}}
        ] do
      activity_fixture(%{trip_id: trip.id, day_index: day, name: name, location: location})
    end

    accommodation_fixture(%{
      trip_id: trip.id,
      name: "Berlin hotel",
      start_day: 0,
      end_day: 1,
      location: %{lat: 52.52, lon: 13.41, address: "Hotel street, Berlin"}
    })

    accommodation_fixture(%{
      trip_id: trip.id,
      name: "Hamburg hotel",
      start_day: 2,
      end_day: 2,
      location: %{lat: 53.55, lon: 10.01, address: "Hotel street, Hamburg"}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 2,
      departure_city_id: berlin.id,
      arrival_city_id: hamburg.id,
      departure_station: "Berlin Central",
      arrival_station: "Hamburg Central",
      departure_location: %{lat: 52.525, lon: 13.369, address: "PRIVATE STATION ADDRESS"},
      arrival_location: %{lat: 53.553, lon: 10.007}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 2,
      transport_mode: "flight",
      departure_city_id: berlin.id,
      arrival_city_id: hamburg.id,
      departure_station: "BER — Berlin Brandenburg Airport",
      arrival_station: "Hamburg Central",
      departure_location: %{lat: 52.3667, lon: 13.5033},
      arrival_location: %{lat: 53.553, lon: 10.007}
    })

    country = country_fixture()
    region = region_fixture(country)
    home = city_fixture(country, region)

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 0,
      transport_mode: "flight",
      departure_city_id: home.id,
      arrival_city_id: berlin.id,
      departure_station: "Home airport",
      arrival_station: "Berlin Central",
      departure_location: %{lat: 49.0097, lon: 2.5479},
      arrival_location: %{lat: 52.525, lon: 13.369}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      day_index: 2,
      departure_city_id: hamburg.id,
      arrival_city_id: home.id,
      departure_station: "Hamburg Central",
      arrival_station: "Home railway station",
      departure_location: %{lat: 53.553, lon: 10.007},
      arrival_location: %{lat: 48.8809, lon: 2.3553}
    })

    mapbox = Application.get_env(:hamster_travel, :mapbox, [])

    put_test_env(
      :hamster_travel,
      :mapbox,
      Keyword.merge(mapbox,
        access_token: "pk.e2e",
        planning_style_url: "https://maps.example.test/style.json"
      )
    )

    places = Application.fetch_env!(:hamster_travel, :places)
    put_test_env(:hamster_travel, :places, Keyword.put(places, :provider, PlaceSearch))

    base_url = start_browser_server!()

    {output, status} =
      System.cmd("npm", ["test", "--", "map_planning.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_MAP_TRIP", trip.slug},
          {"E2E_MAP_READER_EMAIL", reader.email}
        ]
      )

    assert status == 0, output
    IO.write(output)
    activities = Planning.list_activities(trip)
    assert Enum.find(activities, &(&1.name == "Family walk")).location.lat

    assert Enum.find(activities, &(&1.name == "Museum Island edited")).location.address ==
             "Museum Island, Berlin"

    assert Enum.find(activities, &(&1.name == "Unscheduled cafe")).location == nil

    assert hd(Planning.activity_map(Planning.get_trip!(trip.id), %{}).activity_legs).mode ==
             "driving"
  end

  test "Chromium map export downloads and file import compatibility" do
    user = user_fixture()

    trip =
      trip_fixture(user, %{
        name: "Paris & Kyoto getaway",
        start_date: ~D[2027-05-01],
        end_date: ~D[2027-05-03]
      })

    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")
    {:ok, _} = Planning.create_destination(trip, %{city_id: hamburg.id, start_day: 0, end_day: 2})

    for {name, day, location, description} <- [
          {"Musée & gardens", 0, %{lat: 48.8606, lon: 2.3376, address: "Rue de Rivoli, Paris"},
           "<p>Open 09:00–18:00.</p>"},
          {"Riverside walk", 0, %{lat: 48.85, lon: 2.35}, nil},
          {"城公園", 1, %{lat: 34.6873, lon: 135.5262}, nil},
          {"Decide later", 2, nil, nil}
        ] do
      activity_fixture(%{
        trip_id: trip.id,
        day_index: day,
        name: name,
        location: location,
        description: description
      })
    end

    {:ok, _} =
      Planning.create_bookmarked_place(trip, user, %{
        name: "Picnic market",
        description: "Daily 08:00–20:00. Pick up picnic supplies.",
        location: %{lat: 48.852, lon: 2.352, address: "Market street", location_source: :manual}
      })

    accommodation_fixture(%{
      trip_id: trip.id,
      name: "Riverside hotel",
      start_day: 0,
      end_day: 1,
      location: %{lat: 48.853, lon: 2.353, address: "Hotel street"}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      departure_city_id: berlin.id,
      arrival_city_id: hamburg.id,
      departure_station: "Home airport",
      arrival_station: "Central station",
      departure_location: %{lat: 52.3, lon: 13.5},
      arrival_location: %{lat: 48.88, lon: 2.35}
    })

    transfer_fixture(%{
      trip_id: trip.id,
      departure_city_id: hamburg.id,
      arrival_city_id: hamburg.id,
      departure_station: "Central station",
      arrival_station: "Destination airport",
      departure_location: %{lat: 48.88, lon: 2.35},
      arrival_location: %{lat: 49.0, lon: 2.55}
    })

    base_url = start_browser_server!()

    {output, status} =
      System.cmd("npm", ["test", "--", "map_export.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_EXPORT_TRIP", trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
  end

  defp location_snapshot(place, address? \\ true) do
    fields = ~w(lat lon)a
    fields = if address?, do: [:address | fields], else: fields
    place |> Map.take(fields) |> Jason.encode!() |> Jason.decode!()
  end

  test "Chromium entity and trip photo galleries" do
    user = user_fixture()
    trip = trip_fixture(user, %{name: "Family photo journal"})
    activity = activity_fixture(%{trip_id: trip.id, name: "Morning walk"})

    hotel =
      accommodation_fixture(%{
        trip_id: trip.id,
        name: "Riverside hotel",
        start_day: 0,
        end_day: 0
      })

    transfer = transfer_fixture(%{trip_id: trip.id})
    base_url = start_browser_server!()

    {output, status} =
      System.cmd("npm", ["test", "--", "photos.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_PHOTOS_TRIP", trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
    photos = Planning.list_photos(trip)
    assert length(Planning.entity_photos(photos, "activity", activity.id)) == 5
    assert length(Planning.entity_photos(photos, "accommodation", hotel.id)) == 2
    assert length(Planning.entity_photos(photos, "transfer", transfer.id)) == 2
  end

  test "Chromium displays photos uploaded through MCP" do
    user = user_fixture()
    trip = trip_fixture(user, %{name: "MCP photo gallery"})
    activity = activity_fixture(%{trip_id: trip.id, name: "Museum visit"})

    hotel =
      accommodation_fixture(%{trip_id: trip.id, name: "Canal hotel", start_day: 0, end_day: 0})

    transfer = transfer_fixture(%{trip_id: trip.id})
    base_url = start_browser_server!()

    put_test_env(:hamster_travel, :mcp_photo_req_options,
      plug: {Req.Test, HamsterTravel.Mcp.PhotoDownload}
    )

    Req.Test.stub(HamsterTravel.Mcp.PhotoDownload, fn conn ->
      file = if conn.request_path == "/phone", do: "phone.HEIC", else: "rotated.jpg"
      Plug.Conn.send_resp(conn, 200, File.read!(Path.join(__DIR__, "fixtures/#{file}")))
    end)

    for {type, entity, file, name} <- [
          {"activity", activity, "phone", "phone.HEIC"},
          {"accommodation", hotel, "hotel", "hotel.jpg"},
          {"transfer", transfer, "train", "train.jpg"}
        ] do
      assert {:ok, _} =
               Mcp.call(user, ~w(travel:read travel:write), "upload_trip_photos", %{
                 "request_id" => Ecto.UUID.generate(),
                 "trip_id" => trip.id,
                 "expected_revision" =>
                   HamsterTravel.Mcp.Records.revision(Planning.get_trip!(trip.id)),
                 "entity_type" => type,
                 "entity_id" => entity.id,
                 "photos" => [
                   %{
                     "file_id" => file,
                     "download_url" => "https://files.oaiusercontent.com/#{file}",
                     "file_name" => name
                   }
                 ]
               })
    end

    {output, status} =
      System.cmd("npm", ["test", "--", "mcp_photos.spec.cjs"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_MCP_PHOTOS_TRIP", trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
  end

  test "Chromium trip and atlas workflows" do
    geonames_fixture()
    user = user_fixture()
    cover_trip = trip_fixture(user, %{name: "Cover E2E"})
    offline_trip = trip_fixture(user, %{name: "Offline E2E"})
    notes_trip = trip_fixture(user, %{name: "Offline Notes E2E"})

    note_fixture(%{
      trip_id: notes_trip.id,
      title: "Packing",
      text:
        Mcp.Markdown.to_html("**Bring tickets** for the [museum](https://example.com/museum).")
    })

    note_fixture(%{trip_id: notes_trip.id, title: "Food", text: "<p>Visit the market</p>"})
    editor_trip = trip_fixture(user, %{name: "Editor E2E"})

    note_fixture(%{
      trip_id: editor_trip.id,
      title: "Editor E2E note",
      text: "<p>Original itinerary</p>"
    })

    recovery_trip = trip_fixture(user, %{name: "Recovery E2E"})
    existing_expense = day_expense_fixture(%{trip_id: recovery_trip.id})
    pdf_trip = trip_fixture(user, %{name: "PDF E2E"})
    sheet_trip = trip_fixture(user, %{name: "Expense Sheet E2E"})
    report_trip = trip_fixture(user, %{name: "Financial Report E2E"})

    accommodation_fixture(%{
      trip_id: report_trip.id,
      name: "Riverside hotel",
      expense: %{price: Money.new(:EUR, 300), trip_id: report_trip.id}
    })

    activity_fixture(%{
      trip_id: report_trip.id,
      name: "Museum tickets",
      expense: %{price: Money.new(:EUR, 60), trip_id: report_trip.id}
    })

    report_food = Planning.get_food_budget_category!(report_trip)

    {:ok, _food} =
      Planning.update_budget_category(report_food, %{
        estimated_expense: %{price: Money.new(:EUR, 100)}
      })

    {:ok, _expense} =
      Planning.create_budget_category_actual_expense(report_food, %{price: Money.new(:EUR, 20)})

    mobile_sheet_trip = trip_fixture(user, %{name: "Mobile Expense Sheet E2E", currency: "USD"})
    food = Planning.get_food_budget_category!(sheet_trip)
    {:ok, _other} = Planning.create_budget_category(sheet_trip, %{name: "Other"})

    for {currency, amount} <- [{:EUR, 7}, {:EUR, 11}, {:USD, 22}, {:EUR, 17}, {:EUR, 20}] do
      {:ok, _expense} =
        Planning.create_budget_category_actual_expense(food, %{price: Money.new(currency, amount)})
    end

    base_url = start_browser_server!()

    {output, status} =
      System.cmd("npm", ["test"],
        cd: __DIR__,
        stderr_to_stdout: true,
        env: [
          {"E2E_BASE_URL", base_url},
          {"E2E_EMAIL", user.email},
          {"E2E_PASSWORD", valid_user_password()},
          {"E2E_COVER_TRIP", cover_trip.slug},
          {"E2E_OFFLINE_TRIP", offline_trip.slug},
          {"E2E_NOTES_TRIP", notes_trip.slug},
          {"E2E_EDITOR_TRIP", editor_trip.slug},
          {"E2E_RECOVERY_TRIP", recovery_trip.slug},
          {"E2E_PDF_TRIP", pdf_trip.slug},
          {"E2E_SHEET_TRIP", sheet_trip.slug},
          {"E2E_REPORT_TRIP", report_trip.slug},
          {"E2E_MOBILE_SHEET_TRIP", mobile_sheet_trip.slug}
        ]
      )

    assert status == 0, output
    IO.write(output)
    assert %{file_name: "phone.HEIC"} = Planning.get_trip!(cover_trip.id).cover
    assert Planning.get_trip!(offline_trip.id).name == "Offline E2E updated"

    assert [recovered_expense] =
             recovery_trip
             |> Planning.list_day_expenses()
             |> Enum.reject(&(&1.id == existing_expense.id))

    assert recovered_expense.name == "Airport bus"
    assert recovered_expense.expense.price == Money.new(:EUR, "12.50")
  end

  defp start_browser_server! do
    upload_root = Path.join(System.tmp_dir!(), "hamster-travel-e2e-#{Ecto.UUID.generate()}")
    File.mkdir!(upload_root)
    on_exit(fn -> File.rm_rf!(upload_root) end)

    http_options = Keyword.merge(Endpoint.config(:http), plug: {Server, upload_root}, port: 0)
    server = start_supervised!({Bandit, http_options})
    {:ok, {{127, 0, 0, 1}, port}} = ThousandIsland.listener_info(server)
    base_url = "http://localhost:#{port}"

    put_test_env(:waffle, :storage_dir_prefix, upload_root)
    put_test_env(:waffle, :asset_host, base_url)
    put_test_env(:hamster_travel, :waffle_skip_processing, false)

    base_url
  end

  defp put_test_env(app, key, value) do
    previous = Application.fetch_env(app, key)
    Application.put_env(app, key, value)

    on_exit(fn ->
      case previous do
        {:ok, old_value} -> Application.put_env(app, key, old_value)
        :error -> Application.delete_env(app, key)
      end
    end)
  end
end
