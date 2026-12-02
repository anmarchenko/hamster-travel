defmodule HamsterTravelWeb.Accounts.ProfileLiveTest do
  use HamsterTravelWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Accounts
  alias HamsterTravel.Accounts.UserCover
  alias HamsterTravel.Geo
  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.Trip
  alias HamsterTravel.Repo

  describe "Profile page" do
    test "renders profile stats and visited countries", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      region = region_fixture(france)
      paris = city_fixture(france, region)

      finished_trip_de = trip_fixture(user, %{status: Trip.finished()})

      {:ok, _} =
        Planning.create_destination(finished_trip_de, %{
          city_id: berlin.id,
          start_day: 0,
          end_day: 1
        })

      finished_trip_fr = trip_fixture(user, %{status: Trip.finished()})

      {:ok, _} =
        Planning.create_destination(finished_trip_fr, %{
          city_id: paris.id,
          start_day: 0,
          end_day: 1
        })

      planned_trip = trip_fixture(user, %{status: Trip.planned()})

      {:ok, _} =
        Planning.create_destination(planned_trip, %{city_id: paris.id, start_day: 0, end_day: 1})

      expected_days = finished_trip_de.duration + finished_trip_fr.duration

      {:ok, view, html} = live(conn, ~p"/profile")

      assert html =~ user.name
      assert html =~ "Visited countries"
      assert html =~ france.name
      assert html =~ berlin.country.name
      assert has_element?(view, "#profile-visited-countries-map")
      assert html =~ "data-visited-country-iso3-codes="
      assert html =~ "data-mapbox-style-url="
      stats = stats_map(html)

      assert stats["Total trips"] == "2"
      assert stats["Countries"] == "2"
      assert stats["Days on the road"] == Integer.to_string(expected_days)
    end

    test "renders another user's stats, cover, avatar and visited countries", %{conn: conn} do
      viewer = user_fixture(%{name: "Profile visitor"})

      user =
        user_fixture(%{name: "World traveler", locale: "ru"})
        |> Ecto.Changeset.change(
          avatar_url: "/traveler-avatar.jpg",
          cover_url: "/traveler-cover.jpg"
        )
        |> Repo.update!()

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      paris = city_fixture(france, region_fixture(france))
      trip = trip_fixture(user, %{status: Trip.finished(), duration: 3})

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})

      {:ok, _} = Accounts.create_visited_city(user, %{city_id: paris.id})
      trip_fixture(user, %{status: Trip.planned()})
      trip_fixture(viewer, %{status: Trip.finished(), duration: 10})

      {:ok, view, html} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")

      assert has_element?(view, "h1", user.name)
      assert has_element?(view, "img[src='/traveler-avatar.jpg']")
      assert has_element?(view, "img[src='/traveler-cover.jpg']")
      assert html =~ france.name
      assert html =~ "Germany"
      refute html =~ user.email

      assert stats_map(html) == %{
               "Total trips" => "1",
               "Countries" => "2",
               "Days on the road" => "3"
             }

      assert has_element?(view, "#profile-visited-countries-map")
      refute has_element?(view, "#avatar-upload-form")
      refute has_element?(view, "#cover-upload-form")
      refute has_element?(view, "[data-cover-dropzone]")
      refute has_element?(view, "[phx-click='remove_avatar']")
      refute has_element?(view, "[phx-click='remove_cover']")
      refute has_element?(view, "[phx-click='open_visited_cities_modal']")
      refute has_element?(view, "a[href='/users/settings']")
      refute has_element?(view, "a[href='/users/log_out']")
    end

    test "ignores editing events on another user's profile", %{conn: conn} do
      viewer = user_fixture()

      user =
        user_fixture()
        |> Ecto.Changeset.change(avatar_url: "/avatar.jpg", cover_url: "/cover.jpg")
        |> Repo.update!()

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      {:ok, visited_city} = Accounts.create_visited_city(user, %{city_id: berlin.id})
      {:ok, view, _html} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")

      render_click(view, "open_visited_cities_modal")
      render_click(view, "save_visited_city", %{"visited_city" => %{"city_id" => berlin.id}})
      render_click(view, "delete_visited_city", %{"id" => visited_city.id})
      render_click(view, "remove_avatar")
      render_click(view, "remove_cover")
      render_click(view, "validate_avatar")
      render_click(view, "validate_cover")

      refute has_element?(view, "#profile-visited-cities-modal")
      assert Accounts.get_user!(user.id).avatar_url == "/avatar.jpg"
      assert Accounts.get_user!(user.id).cover_url == "/cover.jpg"
      assert Enum.map(Accounts.list_visited_cities(user), & &1.id) == [visited_city.id]
      assert Accounts.list_visited_cities(viewer) == []
    end

    test "supports the owner's controls when visiting their profile by ID", %{conn: conn} do
      user = user_fixture()
      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/profiles/#{user.id}")

      assert has_element?(view, "#avatar-upload-form")
      assert has_element?(view, "#cover-upload-form")
      assert has_element?(view, "[phx-click='open_visited_cities_modal']")
    end

    test "renders an empty profile for a user with no travel history", %{conn: conn} do
      viewer = user_fixture()
      user = user_fixture()
      {:ok, view, html} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")

      assert html =~ "No visited countries yet."

      assert stats_map(html) == %{
               "Total trips" => "0",
               "Countries" => "0",
               "Days on the road" => "0"
             }

      refute has_element?(view, "#profile-visited-countries-map")
    end

    test "requires login to view another user's profile", %{conn: conn} do
      user = user_fixture()
      assert {:error, redirect} = live(conn, ~p"/profiles/#{user.id}")
      assert {:redirect, %{to: path}} = redirect
      assert path == ~p"/users/log_in"
    end

    test "returns not found for missing or invalid profile IDs", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())

      for id <- [Ecto.UUID.generate(), "invalid-id"] do
        assert_error_sent 404, fn -> get(conn, ~p"/profiles/#{id}") end
      end
    end

    test "adds and removes manually visited cities from profile", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      city_payload = Jason.encode!(%{id: berlin.id, country: berlin.country.iso})

      {:ok, view, html} = live(conn, ~p"/profile")

      assert html =~ "Add more visited cities"
      assert html =~ "No visited countries yet."
      refute has_element?(view, "#profile-visited-countries-map")
      refute has_element?(view, "#profile-visited-cities-modal")

      view
      |> element("button[phx-click='open_visited_cities_modal']", "Add more visited cities")
      |> render_click()

      assert has_element?(view, "#profile-visited-cities-modal")

      render_submit(view, "save_visited_city", %{"visited_city" => %{"city" => city_payload}})

      assert has_element?(view, "#profile-visited-countries-map")
      assert render(view) =~ berlin.country.name

      [visited_city] = Accounts.list_visited_cities(user)

      view
      |> element(
        "#profile-visited-city-#{visited_city.id} button[phx-click='delete_visited_city']"
      )
      |> render_click()

      assert Accounts.list_visited_cities(user) == []
      assert render(view) =~ "No visited countries yet."
      refute has_element?(view, "#profile-visited-countries-map")
    end

    test "redirects if user is not logged in", %{conn: conn} do
      assert {:error, redirect} = live(conn, ~p"/profile")

      assert {:redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/users/log_in"
      assert %{"error" => "Please sign in"} = flash
    end

    test "does not show add-avatar form controls", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      {:ok, view, html} = live(conn, ~p"/profile")

      assert has_element?(view, "form#avatar-upload-form")
      refute has_element?(view, "[data-avatar-dropzone]")
      refute html =~ "Add avatar"
      refute html =~ "Choose image"
    end

    test "shows cover upload controls", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "form#cover-upload-form")
      assert has_element?(view, "[data-cover-dropzone]")
    end

    test "shows remove cover action when user has cover", %{conn: conn} do
      user = user_fixture()
      cover_url = UserCover.url({"cover.jpg", user}, :hero)

      user =
        user
        |> Ecto.Changeset.change(cover_url: cover_url)
        |> Repo.update!()

      conn = log_in_user(conn, user)

      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "button[phx-click='remove_cover']")
    end

    test "removes cover from profile page", %{conn: conn} do
      user = user_fixture()
      cover_url = UserCover.url({"cover.jpg", user}, :hero)

      user =
        user
        |> Ecto.Changeset.change(cover_url: cover_url)
        |> Repo.update!()

      conn = log_in_user(conn, user)

      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> element("button[phx-click='remove_cover']")
      |> render_click()

      assert is_nil(Accounts.get_user!(user.id).cover_url)
    end

    test "shows remove avatar action when user has avatar", %{conn: conn} do
      user =
        user_fixture()
        |> Ecto.Changeset.change(avatar_url: "http://localhost/uploads/users/avatar_thumb.jpg")
        |> Repo.update!()

      conn = log_in_user(conn, user)

      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "button[phx-click='remove_avatar']")
      refute has_element?(view, "[data-avatar-dropzone]")
    end

    test "removes avatar from profile page", %{conn: conn} do
      user =
        user_fixture()
        |> Ecto.Changeset.change(avatar_url: "http://localhost/uploads/users/avatar_thumb.jpg")
        |> Repo.update!()

      conn = log_in_user(conn, user)

      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> element("button[phx-click='remove_avatar']")
      |> render_click()

      assert is_nil(Accounts.get_user!(user.id).avatar_url)
    end
  end

  defp stats_map(html) do
    html
    |> Floki.parse_document!()
    |> Floki.find("div.flex.items-center.gap-4.rounded-2xl")
    |> Enum.reduce(%{}, fn stat, acc ->
      label =
        stat
        |> Floki.find("p.text-xs")
        |> Floki.text()
        |> String.trim()

      value =
        stat
        |> Floki.find("p.text-xl")
        |> Floki.text()
        |> String.trim()

      Map.put(acc, label, value)
    end)
  end
end
