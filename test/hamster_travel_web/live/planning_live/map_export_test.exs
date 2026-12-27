defmodule HamsterTravelWeb.Planning.MapExportTest do
  use HamsterTravelWeb.ConnCase
  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  test "unlocated trips show excluded names and a disabled download", %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    activity_fixture(%{trip_id: trip.id, name: "Choose a cafe", location: nil})

    {:ok, view, _} =
      conn |> log_in_user(user) |> live(~p"/trips/#{trip.slug}?tab=activities&view=map")

    refute has_element?(view, "#trip-offline-header #open-map-export")
    view |> element(".activity-map-filters #open-map-export") |> render_click()
    assert has_element?(view, "#map-export-content", "0 places with coordinates")
    assert has_element?(view, "#map-export-missing", "Choose a cafe")
    assert has_element?(view, "#map-export-content button[disabled]", "Download")
    refute has_element?(view, "#download-map-export")
    view |> element("#map-export-content [phx-value-format=google-maps]") |> render_click()
    assert has_element?(view, "#google-maps-instructions")
    view |> element("#map-export-content [phx-click=close_map_export]") |> render_click()
    refute has_element?(view, "#map-export-modal")
  end

  test "readers can export public trips and see the coordinates available", %{conn: conn} do
    trip = trip_fixture(%{private: false})
    activity_fixture(%{trip_id: trip.id, name: "Museum", location: %{lat: 48.86, lon: 2.34}})

    {:ok, view, _} =
      conn |> log_in_user(user_fixture()) |> live(~p"/trips/#{trip.slug}?tab=activities&view=map")

    view |> element("#open-map-export") |> render_click()
    assert has_element?(view, "#map-export-content", "1 place with coordinates")
    assert has_element?(view, "#download-map-export[href$=organic-maps]")
    refute has_element?(view, "#map-export-missing")
  end
end
