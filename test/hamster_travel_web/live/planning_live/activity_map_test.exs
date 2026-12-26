defmodule HamsterTravelWeb.Planning.ActivityMapTest do
  use HamsterTravelWeb.ConnCase
  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Planning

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
