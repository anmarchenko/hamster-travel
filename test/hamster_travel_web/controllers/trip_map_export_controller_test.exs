defmodule HamsterTravelWeb.TripMapExportControllerTest do
  use HamsterTravelWeb.ConnCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  test "an authorized download contains persisted trip locations and uses private no-store headers",
       %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{private: true})

    activity_fixture(%{
      trip_id: trip.id,
      name: "Persisted museum",
      location: %{lat: 48.86, lon: 2.34}
    })

    for {format, mime} <- [
          {"organic-maps", "application/vnd.google-earth.kmz"},
          {"google-maps", "application/zip"}
        ] do
      response = conn |> log_in_user(user) |> get(~p"/trips/#{trip.slug}/export-map/#{format}")
      assert response.status == 200
      assert get_resp_header(response, "cache-control") == ["private, no-store"]
      assert hd(get_resp_header(response, "content-type")) =~ mime
      assert hd(get_resp_header(response, "content-disposition")) =~ "attachment"
      assert {:ok, files} = :zip.extract(response.resp_body, [:memory])
      assert Enum.any?(files, fn {_, content} -> content =~ "Persisted museum" end)
    end
  end

  test "anonymous download requires login and another user's private trip stays inaccessible", %{
    conn: conn
  } do
    owner = user_fixture()
    trip = trip_fixture(owner, %{private: true})

    assert redirected_to(get(conn, ~p"/trips/#{trip.slug}/export-map/organic-maps")) =~
             "/users/log_in"

    outsider = user_fixture()

    assert_error_sent 404, fn ->
      conn |> log_in_user(outsider) |> get(~p"/trips/#{trip.slug}/export-map/organic-maps")
    end
  end

  test "empty exports redirect with an explanation and unknown formats return 404", %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    response = conn |> log_in_user(user) |> get(~p"/trips/#{trip.slug}/export-map/organic-maps")
    assert redirected_to(response) == ~p"/trips/#{trip.slug}"
    assert Phoenix.Flash.get(response.assigns.flash, :error) =~ "coordinates"

    assert (conn |> log_in_user(user) |> get(~p"/trips/#{trip.slug}/export-map/unknown")).status ==
             404
  end
end
