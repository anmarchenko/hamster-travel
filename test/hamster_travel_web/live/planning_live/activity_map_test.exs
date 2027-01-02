defmodule HamsterTravelWeb.Planning.ActivityMapTest do
  use HamsterTravelWeb.ConnCase
  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Planning

  defmodule MapLookup do
    def available?, do: true

    def nearby_places(["bars"], _, _), do: {:ok, []}
    def nearby_places(["parks"], _, _), do: {:error, :provider_error}

    def nearby_places(_, _, _) do
      {:ok,
       [
         %HamsterTravel.Places.PlaceSuggestion{
           name: "Market",
           address: "Market road",
           lat: 52.51,
           lon: 13.42,
           provider_id: "nearby-market",
           category: "commercial.supermarket"
         }
       ]}
    end

    def search_places(_, _) do
      {:ok,
       [
         %HamsterTravel.Places.PlaceSuggestion{
           name: "Map gallery",
           address: "Gallery street",
           lat: 52.51,
           lon: 13.42,
           provider_id: "map-gallery",
           category: "entertainment.museum"
         }
       ]}
    end

    def suggest_places(query, options), do: search_places(query, options)

    def place_details("nearby-market", _) do
      {:ok, %HamsterTravel.Places.PlaceDetails{website: "https://market.example/"}}
    end

    def place_details("map-gallery", _) do
      {:ok,
       %HamsterTravel.Places.PlaceDetails{
         website: "https://gallery.example/",
         opening_hours: "Mo 09:00-18:00"
       }}
    end

    def map_place_details(%{name: "Unavailable"}, _), do: {:error, :provider_error}

    def map_place_details(_, _) do
      %HamsterTravel.Places.PlaceDetails{
        name: "Map cafe",
        address: "Fetched cafe street",
        provider_id: "map-cafe",
        website: "https://cafe.example/",
        opening_hours: "Mo 09:00-18:00",
        introduction: "A cafe by the harbour.",
        wikipedia_url: "https://en.wikipedia.org/wiki/Cafe"
      }
      |> then(&{:ok, &1})
    end
  end

  setup %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    geonames_fixture()
    city = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    {:ok, _} = Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 2})

    activity =
      activity_fixture(%{trip_id: trip.id, name: "Map museum", location: %{lat: 52.5, lon: 13.4}})

    %{conn: log_in_user(conn, user), user: user, trip: trip, activity: activity}
  end

  test "the existing list is default and map filters keep the sidebar in sync", ctx do
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities")
    assert has_element?(view, "[data-activity-id='#{ctx.activity.id}']")
    refute has_element?(view, "#trip-activity-map")
    view |> element("[phx-value-view=map]") |> render_click()
    assert has_element?(view, "#trip-activity-map")
    refute has_element?(view, "[data-activity-drop-zone]")
    assert snapshot(view)["scope"] == "all"
    view |> element("#trip-activity-map [phx-click=map_day][phx-value-day='2']") |> render_click()
    assert snapshot(view)["day"] == 1
    assert snapshot(view)["scope"] == "all"
    view |> element("[phx-value-scope=day]") |> render_click()
    assert snapshot(view)["scope"] == "day"
    assert snapshot(view)["pins"] == []
    refute has_element?(view, "#activity-map-day")
    assert has_element?(view, "#trip-activity-map select#activity-map-sidebar-day")

    view |> form("#activity-map-sidebar-day-form", %{"day" => "1"}) |> render_change()
    assert snapshot(view)["day"] == 0
    assert [%{"entity_id" => activity_id}] = snapshot(view)["pins"]
    assert activity_id == ctx.activity.id

    view |> element("[phx-click=map_day][phx-value-day='2']") |> render_click()
    assert snapshot(view)["scope"] == "day"
    assert snapshot(view)["day"] == 1
    assert snapshot(view)["pins"] == []
    view |> element("[phx-click=map_day][phx-value-day='1']") |> render_click()
    assert snapshot(view)["day"] == 0
    assert [%{"entity_id" => ^activity_id}] = snapshot(view)["pins"]
  end

  test "compact map follows the day picker and keeps the selected day on resize", ctx do
    {:ok, view, _} =
      live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&scope=all&day=2")

    assert [_] = snapshot(view)["pins"]
    view |> with_target("#trip-activity-map") |> render_hook("map_viewport", %{compact: true})
    assert %{"scope" => "day", "day" => 1, "pins" => []} = snapshot(view)

    view |> with_target("#trip-activity-map") |> render_hook("map_viewport", %{compact: false})
    assert %{"scope" => "all", "day" => 1, "pins" => [_]} = snapshot(view)

    view |> with_target("#trip-activity-map") |> render_hook("map_viewport", %{compact: true})
    view |> form("#activity-map-sidebar-day-form", %{"day" => "1"}) |> render_change()
    assert %{"scope" => "day", "day" => 0, "pins" => [pin]} = snapshot(view)
    assert pin["entity_id"] == ctx.activity.id

    view |> with_target("#trip-activity-map") |> render_hook("map_viewport", %{compact: false})
    assert %{"scope" => "day", "day" => 0, "pins" => [_]} = snapshot(view)
  end

  test "Today opens the matching map day during a trip", ctx do
    {:ok, view, _} =
      live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&scope=all&day=1")

    shortcut = "#trip-activity-map [phx-click=map_today]"
    hook = with_target(view, "#trip-activity-map")

    render_hook(hook, "map_local_date", %{
      date: Date.add(ctx.trip.start_date, -1) |> Date.to_iso8601()
    })

    refute has_element?(view, shortcut)

    render_hook(hook, "map_local_date", %{
      date: Date.add(ctx.trip.start_date, 1) |> Date.to_iso8601()
    })

    assert has_element?(view, shortcut, "Today")
    view |> element(shortcut) |> render_click()
    assert %{"scope" => "day", "day" => 1} = snapshot(view)
    assert has_element?(view, shortcut <> ~s([aria-current="date"]))

    render_hook(hook, "map_local_date", %{
      date: Date.add(ctx.trip.start_date, ctx.trip.duration) |> Date.to_iso8601()
    })

    refute has_element?(view, shortcut)
  end

  test "opening map view selects All days after a previous city or day filter", ctx do
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    for scope <- ~w(city day) do
      view |> element("[phx-value-scope=#{scope}]") |> render_click()

      view
      |> form("#activity-map-sidebar-day-form", %{"day" => "2"})
      |> render_change()

      view |> element("[phx-value-view=list]") |> render_click()
      view |> element("[phx-value-view=map]") |> render_click()
      assert snapshot(view)["scope"] == "all"
      assert snapshot(view)["day"] == 1
      assert length(snapshot(view)["pins"]) == 1
      assert has_element?(view, "[phx-value-scope=all][aria-pressed=true]")
    end
  end

  test "city tabs select the matching day and map pins", ctx do
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")

    {:ok, _} =
      Planning.create_destination(ctx.trip, %{city_id: hamburg.id, start_day: 2, end_day: 2})

    harbour =
      activity_fixture(%{
        trip_id: ctx.trip.id,
        day_index: 2,
        name: "Harbour",
        location: %{lat: 53.55, lon: 10.0}
      })

    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    view |> element("[phx-value-scope=city]") |> render_click()
    refute has_element?(view, "select#activity-map-city")
    assert has_element?(view, "#activity-map-cities button[aria-pressed=true]", "Berlin")
    view |> element("#activity-map-cities [phx-value-city_id='#{hamburg.id}']") |> render_click()
    assert has_element?(view, "#activity-map-cities button[aria-pressed=true]", "Hamburg")
    assert snapshot(view)["scope"] == "city"
    assert snapshot(view)["day"] == 2
    assert [%{"entity_id" => id}] = snapshot(view)["pins"]
    assert id == harbour.id
    view |> element("[phx-click=map_add]") |> render_click()
    assert has_element?(view, "#activity-map-cities button[disabled]")
  end

  test "the hotel frames a single-activity day without adding activity records", ctx do
    accommodation_fixture(%{
      trip_id: ctx.trip.id,
      name: "City hotel",
      start_day: 0,
      end_day: 1,
      location: %{lat: 52.52, lon: 13.41}
    })

    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    refute render(view) =~ "Start at hotel"
    refute render(view) =~ "Return to hotel"
    assert has_element?(view, "[data-map-hotel-endpoint=end]", "City hotel")

    assert has_element?(
             view,
             "[data-map-hotel-endpoint=start] [phx-click=map_hotel_route_mode][phx-value-mode=driving]"
           )

    assert has_element?(view, "[data-map-hotel-endpoint=start]", "City hotel")
    assert Enum.map(snapshot(view)["legs"], & &1["kind"]) == ["hotel", "hotel"]
    assert length(Planning.list_activities(ctx.trip)) == 1
    view |> form("#activity-map-sidebar-day-form", %{"day" => "2"}) |> render_change()
    refute has_element?(view, "[data-map-hotel-endpoint]")
    assert snapshot(view)["legs"] == []
  end

  test "activity cards keep one compact view with icon actions", ctx do
    {:ok, _} =
      Planning.update_activity(ctx.activity, %{
        description: "This description stays outside map cards."
      })

    temporary = activity_fixture(%{trip_id: ctx.trip.id, name: "Temporary stop"})
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    card = "#map-activity-#{ctx.activity.id}"
    assert has_element?(view, "#{card} .activity-map-card-actions [phx-click=map_edit]")
    assert has_element?(view, "#{card} .activity-map-card-actions [phx-click=map_begin_place]")
    assert has_element?(view, "#{card} .activity-map-card-actions [phx-click=map_delete]")
    view |> element("#{card} .activity-map-card-main") |> render_click()
    assert has_element?(view, "#{card}.is-selected")
    refute has_element?(view, "#{card} .activity-map-details")
    refute view |> element(card) |> render() =~ "This description stays outside map cards."

    assert Planning.get_activity!(ctx.activity.id).description ==
             "This description stays outside map cards."

    view |> element("#map-activity-#{temporary.id} [phx-click=map_delete]") |> render_click()
    refute has_element?(view, "#map-activity-#{temporary.id}")
    assert snapshot(view)["selected"] == "activity-#{ctx.activity.id}"
  end

  test "ordering arrows follow the activity position and move in both directions", ctx do
    park = activity_fixture(%{trip_id: ctx.trip.id, name: "Park"})
    cafe = activity_fixture(%{trip_id: ctx.trip.id, name: "Cafe"})
    other = activity_fixture(%{trip_id: ctx.trip.id, name: "Other day", day_index: 1})
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    card = "#map-activity-#{ctx.activity.id}"
    refute has_element?(view, "#{card} .activity-map-details")
    refute has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=up]")
    assert has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=down]")
    assert activity_order(ctx.trip) == [ctx.activity.id, park.id, cafe.id]

    view |> element("#{card} [phx-click=map_reorder][phx-value-direction=down]") |> render_click()
    assert activity_order(ctx.trip) == [park.id, ctx.activity.id, cafe.id]
    assert has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=up]")
    assert has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=down]")
    view |> element("#{card} [phx-click=map_reorder][phx-value-direction=down]") |> render_click()
    assert activity_order(ctx.trip) == [park.id, cafe.id, ctx.activity.id]
    refute has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=down]")
    view |> element("#{card} [phx-click=map_reorder][phx-value-direction=up]") |> render_click()
    view |> element("#{card} [phx-click=map_reorder][phx-value-direction=up]") |> render_click()
    assert activity_order(ctx.trip) == [ctx.activity.id, park.id, cafe.id]
    refute has_element?(view, "#{card} [phx-click=map_reorder][phx-value-direction=up]")
    assert Planning.get_activity!(other.id).day_index == 1
  end

  test "the calendar moves an activity to the end of another day and preserves its location",
       ctx do
    target = activity_fixture(%{trip_id: ctx.trip.id, day_index: 1, name: "Already planned"})
    original = Planning.get_activity!(ctx.activity.id)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    card = "#map-activity-#{ctx.activity.id}"

    view |> element("#{card} [phx-click=map_open_move_day]") |> render_click()
    assert has_element?(view, "#map-move-activity-modal [data-day-index='0'][disabled]")
    assert has_element?(view, "#map-move-activity-modal", "Map museum")
    assert snapshot(view)["editing"]
    view |> element("#map-move-activity-modal [data-day-index='1']") |> render_click()

    refute has_element?(view, "#map-move-activity-modal")
    refute has_element?(view, card)
    assert snapshot(view)["day"] == 0
    moved = Planning.get_activity!(ctx.activity.id)
    assert moved.day_index == 1
    assert moved.location.id == original.location.id
    assert moved.location == original.location
    assert moved.expense.id == original.expense.id
    assert moved.description == original.description

    assert Planning.activities_for_day(1, Planning.list_activities(ctx.trip)) |> Enum.map(& &1.id) ==
             [target.id, original.id]

    assert Enum.find(snapshot(view)["pins"], &(&1["id"] == "activity-#{original.id}"))["day"] == 1
  end

  test "the day picker rejects invalid days, foreign activities and readers", ctx do
    other_trip = trip_fixture(ctx.user, %{})
    foreign = activity_fixture(%{trip_id: other_trip.id})
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_open_move_day", %{id: to_string(foreign.id)})

    refute has_element?(view, "#map-move-activity-modal")

    view
    |> element("#map-activity-#{ctx.activity.id} [phx-click=map_open_move_day]")
    |> render_click()

    for day <- ["-1", to_string(ctx.trip.duration), "invalid", "0"] do
      view |> with_target("#trip-activity-map") |> render_hook("map_move_day", %{day: day})
      assert Planning.get_activity!(ctx.activity.id).day_index == 0
      assert has_element?(view, "#map-move-activity-modal [role=alert]")
    end

    view |> with_target("#trip-activity-map") |> render_hook("map_close_move_day", %{})
    refute has_element?(view, "#map-move-activity-modal")
    assert Planning.get_activity!(foreign.id).day_index == 0

    reader = user_fixture()

    {:ok, readonly, _} =
      live(log_in_user(ctx.conn, reader), ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    refute has_element?(readonly, "[phx-click=map_open_move_day]")

    readonly
    |> with_target("#trip-activity-map")
    |> render_hook("map_open_move_day", %{id: to_string(ctx.activity.id)})

    readonly |> with_target("#trip-activity-map") |> render_hook("map_move_day", %{day: "1"})
    refute has_element?(readonly, "#map-move-activity-modal")
    assert Planning.get_activity!(ctx.activity.id).day_index == 0
  end

  test "the map reuses the activity form and guards view switching while editing", ctx do
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    view |> element("[phx-value-id='activity-#{ctx.activity.id}']") |> render_click()
    refute has_element?(view, "[phx-click=map_reorder]")
    view |> element("[phx-click=map_edit]") |> render_click()
    assert has_element?(view, "#activity-map-editor")
    assert has_element?(view, "#activity-map-view[hidden]")
    refute has_element?(view, "#activity-map-form-modal")
    assert has_element?(view, "[phx-value-view=list][disabled]")

    refute has_element?(
             view,
             "input[name*=latitude], input[name*=longitude], input[name*=manual_location]"
           )

    view
    |> element("#activity-map-editor form")
    |> render_submit(%{"activity" => %{"name" => "Map museum edited"}})

    assert Planning.get_activity!(ctx.activity.id).name == "Map museum edited"
    refute has_element?(view, "#activity-map-editor")
    assert has_element?(view, "#activity-map-view:not([hidden])")
  end

  test "canceling an inline activity form restores the map and its filters", ctx do
    {:ok, view, _} =
      live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&scope=day&day=2")

    view |> element("[phx-click=map_add]") |> render_click()
    assert has_element?(view, "#activity-map-editor form")
    assert snapshot(view)["editing"]

    view
    |> element("#activity-map-editor .activity-form-mobile-actions [phx-click=cancel]")
    |> render_click()

    refute has_element?(view, "#activity-map-editor")
    refute snapshot(view)["editing"]
    assert snapshot(view)["scope"] == "day"
    assert snapshot(view)["day"] == 1
    assert length(Planning.list_activities(ctx.trip)) == 1
  end

  test "search results open map details and save the verified location on the selected day",
       ctx do
    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&day=2")

    view
    |> with_target("#map-place-search-input")
    |> render_hook("suggest", %{query: "Map gallery", revision: 1})

    render_async(view)

    key =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#map-place-search-input [data-location-key]")
      |> Floki.attribute("data-location-key")
      |> hd()

    view
    |> with_target("#map-place-search-input")
    |> render_hook("select_location", %{
      query: "Map gallery",
      revision: 1,
      key: key,
      form: "activity[query]=Map+gallery"
    })

    assert_push_event(view, "activity-map-search-result", %{selection: ^key, name: "Map gallery"})
    assert length(Planning.list_activities(ctx.trip)) == 1

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_inspect_place", %{
      name: "Forged client name",
      lat: 1.0,
      lon: 2.0,
      request: 1,
      selection: key
    })

    render_async(view)
    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
    activity = Enum.find(Planning.list_activities(ctx.trip), &(&1.name == "Map gallery"))
    assert activity.day_index == 1
    assert activity.location.lat == 52.51
    assert activity.location.lon == 13.42
    assert activity.location.address == "Gallery street"
    assert activity.location.location_provider_id == "map-gallery"
    assert activity.link == "https://gallery.example/"
    assert activity.description =~ "Mon 09:00-18:00"
    refute has_element?(view, "#activity-map-editor")
  end

  test "category discovery keeps the plan and adds a verified nearby place directly", ctx do
    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&day=2")
    assert snapshot(view)["nearby_categories"] == []
    view |> element("[data-map-category=restaurants]") |> render_click()
    view |> element("[data-map-category=groceries]") |> render_click()
    assert snapshot(view)["nearby_categories"] == ["restaurants", "groceries"]
    bounds = %{west: 13.3, south: 52.4, east: 13.5, north: 52.6}

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_nearby", %{request: 1, bounds: bounds})

    render_async(view)

    assert_push_event(view, "activity-map-nearby", %{
      request: 1,
      error: false,
      places: [%{selection: key, group: "groceries"}]
    })

    assert length(Planning.list_activities(ctx.trip)) == 1

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_inspect_place", %{
      request: 1,
      selection: key,
      name: "Client name",
      lat: 0,
      lon: 0
    })

    render_async(view)
    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
    place = Enum.find(Planning.list_activities(ctx.trip), &(&1.name == "Market"))
    assert place.day_index == 1
    assert place.location.address == "Market road"
    assert place.location.lat == 52.51
    assert place.location.location_provider_id == "nearby-market"
    assert place.link == "https://market.example/"
    refute has_element?(view, "#activity-map-editor")
    assert Enum.any?(Planning.list_activities(ctx.trip), &(&1.id == ctx.activity.id))
  end

  test "category discovery reports empty and failed areas and supports clearing a filter", ctx do
    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    bounds = %{west: 13.3, south: 52.4, east: 13.5, north: 52.6}

    for {category, error} <- [{"bars", false}, {"parks", true}] do
      view |> element("[data-map-category=#{category}]") |> render_click()

      view
      |> with_target("#trip-activity-map")
      |> render_hook("map_nearby", %{request: 1, bounds: bounds})

      render_async(view)
      assert_push_event(view, "activity-map-nearby", %{error: ^error, places: []})
      view |> element("[data-map-category=#{category}]") |> render_click()
      assert snapshot(view)["nearby_categories"] == []
    end
  end

  test "bookmarks save outside the day plan and can be edited and removed from the map", ctx do
    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&day=2")
    legs = snapshot(view)["legs"]

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_inspect_place", %{
      request: 1,
      name: "Map cafe",
      lat: 52.51,
      lon: 13.42
    })

    render_async(view)
    view |> with_target("#trip-activity-map") |> render_hook("map_bookmark_place", %{request: 1})
    assert [bookmark] = Planning.list_bookmarked_places(ctx.trip)
    assert bookmark.description =~ "Mon 09:00-18:00"
    assert bookmark.location.address == "Fetched cafe street"
    assert Enum.count(snapshot(view)["pins"], &(&1["kind"] == "bookmark")) == 1
    assert snapshot(view)["legs"] == legs
    assert length(Planning.list_activities(ctx.trip)) == 1
    refute has_element?(view, "[data-map-activity]", "Map cafe")
    view |> with_target("#trip-activity-map") |> render_hook("map_bookmark_place", %{request: 1})
    assert length(Planning.list_bookmarked_places(ctx.trip)) == 1

    for day <- ["1", "3"] do
      view |> form("#activity-map-sidebar-day-form", %{"day" => day}) |> render_change()
      assert Enum.any?(snapshot(view)["pins"], &(&1["kind"] == "bookmark"))
    end

    view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()
    view |> element("#map-bookmarks-list [phx-click=map_edit_bookmark]") |> render_click()
    assert has_element?(view, "#activity-map-editor #bookmarked-place-form")
    refute has_element?(view, "#activity-map-editor [name='bookmarked_place[day_index]']")
    refute has_element?(view, "#activity-map-editor [name='bookmarked_place[link]']")
    refute has_element?(view, "#activity-map-editor input[type=number]")

    view
    |> form("#bookmarked-place-form", %{"bookmarked_place" => %{"name" => ""}})
    |> render_submit()

    assert has_element?(view, "#bookmarked-place-form", "can't be blank")

    view
    |> form("#bookmarked-place-form", %{
      "bookmarked_place" => %{
        "name" => "Saved cafe",
        "description" => "Mon 09:00–18:00. Try the pastries.",
        "location" => %{"address" => "Fetched cafe street"}
      }
    })
    |> render_submit()

    refute has_element?(view, "#activity-map-editor")
    assert [updated] = Planning.list_bookmarked_places(ctx.trip)
    assert updated.name == "Saved cafe"
    assert updated.location.lat == 52.51
    view |> element("[phx-value-view=list]") |> render_click()
    refute has_element?(view, "[data-activity-id]", "Saved cafe")
    refute render(view) =~ "Try the pastries."
    view |> element("[phx-value-view=map]") |> render_click()
    view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()
    view |> element("#map-bookmarks-list [phx-click=map_delete_bookmark]") |> render_click()
    assert Planning.list_bookmarked_places(ctx.trip) == []
    refute Enum.any?(snapshot(view)["pins"], &(&1["kind"] == "bookmark"))
  end

  test "a freeform bookmark can be created through the map menu without coordinates", ctx do
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()
    view |> element("[phx-click=map_new_bookmark]") |> render_click()
    refute has_element?(view, "#bookmarked-place-form", "can't be blank")

    view
    |> form("#bookmarked-place-form", %{
      "bookmarked_place" => %{
        "name" => "Coffee recommendation",
        "location" => %{"address" => "Ask at reception"},
        "description" => "Check the opening hours. Try the pastries."
      }
    })
    |> render_submit()

    refute has_element?(view, "#bookmarked-place-form")
    assert [bookmark] = Planning.list_bookmarked_places(ctx.trip)
    assert bookmark.name == "Coffee recommendation"
    assert bookmark.location.address == "Ask at reception"
    assert bookmark.location.lat == nil
    assert Enum.all?(snapshot(view)["pins"], &(&1["kind"] != "bookmark"))
    assert length(Planning.list_activities(ctx.trip)) == 1
  end

  test "bookmarks without a map position remain editable, and readers cannot change them", ctx do
    {:ok, bookmark} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{name: "Freeform bookmark"})

    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()

    assert has_element?(
             view,
             "#map-bookmarks-list .activity-map-bookmark-name[disabled]",
             bookmark.name
           )

    assert has_element?(view, "#map-bookmarks-list [phx-click=map_edit_bookmark]")
    reader = user_fixture()

    {:ok, reader_view, _} =
      live(log_in_user(ctx.conn, reader), ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    reader_view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()
    refute has_element?(reader_view, "#map-bookmarks-list [phx-click=map_edit_bookmark]")
    refute has_element?(reader_view, "#map-bookmarks-list [phx-click=map_delete_bookmark]")

    reader_view
    |> with_target("#trip-activity-map")
    |> render_hook("map_delete_bookmark", %{id: to_string(bookmark.id)})

    reader_view
    |> with_target("#trip-activity-map")
    |> render_hook("map_edit_bookmark", %{id: to_string(bookmark.id)})

    refute has_element?(reader_view, "#bookmarked-place-form")
    assert length(Planning.list_bookmarked_places(ctx.trip)) == 1
  end

  test "a map place saves immediately on the selected day with its point", ctx do
    {:ok, view, _} =
      live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map&day=2")

    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    place = %{name: "Map cafe", lat: 52.51, lon: 13.42, request: 1}
    view |> with_target("#trip-activity-map") |> render_hook("map_inspect_place", place)
    render_async(view)
    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
    refute has_element?(view, "#activity-map-editor")
    activity = Enum.find(Planning.list_activities(ctx.trip), &(&1.name == "Map cafe"))
    assert activity.day_index == 1
    assert activity.priority == 2
    assert activity.location.lat == 52.51
    assert activity.location.lon == 13.42
    assert activity.location.address == "Fetched cafe street"
    assert activity.link == "https://cafe.example/"
    assert activity.description =~ "Mon 09:00-18:00"
    assert activity.description =~ "A cafe by the harbour."
    assert activity.location.location_source == :geoapify_place
    assert has_element?(view, "#map-activity-#{activity.id}", "Map cafe")

    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
    assert length(Planning.list_activities(ctx.trip)) == 2
  end

  test "stale map selections are rejected and failed lookups preserve optional locations", ctx do
    previous = Application.fetch_env!(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(previous, :provider, MapLookup))
    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_inspect_place", %{request: 1, name: "Map cafe", lat: 52.51, lon: 13.42})

    render_async(view)

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_inspect_place", %{request: 2, name: "Unavailable", lat: 52.52, lon: 13.43})

    render_async(view)
    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
    assert length(Planning.list_activities(ctx.trip)) == 1
    view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 2})
    activity = Enum.find(Planning.list_activities(ctx.trip), &(&1.name == "Unavailable"))
    assert activity.location.lat == 52.52
    assert activity.location.address == nil
    assert activity.link == nil
    assert activity.description == nil
  end

  test "invalid map points and readers cannot add map activities", ctx do
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    for place <- [
          %{name: "", lat: 52.5, lon: 13.4},
          %{name: "Place", lat: 91, lon: 13.4},
          %{name: "Place", lat: 52.5, lon: -181},
          %{name: "Place", lat: "52.5", lon: 13.4},
          %{name: "Place"}
        ] do
      view
      |> with_target("#trip-activity-map")
      |> render_hook("map_inspect_place", Map.put(place, :request, 1))

      view |> with_target("#trip-activity-map") |> render_hook("map_add_place", %{request: 1})
      refute has_element?(view, "#activity-map-editor")
    end

    reader = user_fixture()

    {:ok, view, _} =
      live(log_in_user(ctx.conn, reader), ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")

    view
    |> with_target("#trip-activity-map")
    |> render_hook("map_add_place", %{name: "Place", lat: 52.5, lon: 13.4})

    refute has_element?(view, "#activity-map-editor")
    assert length(Planning.list_activities(ctx.trip)) == 1
  end

  test "an activity without coordinates can be placed directly from its icon", ctx do
    unlocated = activity_fixture(%{trip_id: ctx.trip.id, name: "Freeform walk", location: nil})
    {:ok, view, _} = live(ctx.conn, ~p"/trips/#{ctx.trip.slug}?tab=activities&view=map")
    assert snapshot(view)["selected"] == nil
    assert has_element?(view, "#map-activity-#{unlocated.id} [phx-click=map_begin_place]")
    view |> element("#map-activity-#{unlocated.id} [phx-click=map_begin_place]") |> render_click()
    id = unlocated.id
    assert_push_event(view, "activity-map-place", %{id: ^id})
  end

  defp activity_order(trip),
    do:
      trip
      |> Planning.list_activities()
      |> then(&Planning.activities_for_day(0, &1))
      |> Enum.map(& &1.id)

  defp snapshot(view) do
    view
    |> render()
    |> Floki.parse_document!()
    |> Floki.find("#trip-activity-map")
    |> Floki.attribute("data-snapshot")
    |> hd()
    |> Jason.decode!()
  end
end
