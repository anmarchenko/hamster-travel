defmodule HamsterTravelWeb.Planning.IndexPlansTest do
  use HamsterTravelWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Planning
  alias HamsterTravel.Repo

  describe "Index plans page" do
    test "renders plans page for authenticated user", %{conn: conn} do
      # Create a user and log them in
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create some trips for the user to ensure there's data to display
      trip_fixture(%{author_id: user.id, status: "1_planned"})
      trip_fixture(%{author_id: user.id, status: "1_planned"})

      # Visit the plans page
      {:ok, view, html} = live(conn, ~p"/plans")

      # Assert the page renders successfully
      assert html =~ "Travels"

      # Verify that the plans are displayed
      assert has_element?(view, "div.grid.grid-cols-1")

      # Verify that we have at least one trip card
      assert has_element?(view, ".flex.flex-row")

      # Check for the "Planned" status badge
      assert has_element?(view, "span", "Planned")

      # Check for the Create trip button
      assert has_element?(view, "a", "Create trip")
      assert has_element?(view, "#plans-search-input")
    end

    test "flags on trip cards and itineraries open the destination guide", %{conn: conn} do
      geonames_fixture()
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(user, %{})
      berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})

      {:ok, plans, _} = live(conn, ~p"/plans")

      link = "a[href='/atlas/DE'][target='_blank'][rel='noopener noreferrer']"
      assert has_element?(plans, "#trips-grid #{link} img")

      {:ok, itinerary, html} = live(conn, ~p"/trips/#{trip.slug}")
      assert has_element?(itinerary, "#trip-offline-header #{link} img")
      doc = Floki.parse_document!(html)
      flags = Floki.find(doc, "img[src='https://flagcdn.com/de.svg']")
      assert length(flags) > 1
      assert flags == Floki.find(doc, "#{link} img[src='https://flagcdn.com/de.svg']")
    end

    test "author avatar opens their profile", %{conn: conn} do
      user = user_fixture()
      trip_fixture(user, %{status: "1_planned"})
      conn = log_in_user(conn, user)
      {:ok, view, _html} = live(conn, ~p"/plans")

      {:ok, profile, _html} =
        view
        |> element("#trips-grid a[href='/profiles/#{user.id}']")
        |> render_click()
        |> follow_redirect(conn, ~p"/profiles/#{user.id}")

      assert has_element?(profile, "h1", user.name)
    end

    test "renders plans page with no plans", %{conn: conn} do
      # Create a user and log them in
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Visit the plans page without creating any plans
      {:ok, _view, html} = live(conn, ~p"/plans")

      # Assert the page renders successfully
      assert html =~ "Travels"

      # Check for the empty-state CTA
      assert html =~ "No adventures yet"
      assert html =~ "Plan your first trip"
    end

    test "shows pagination when plans exceed one page", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      for idx <- 1..13 do
        trip_fixture(%{author_id: user.id, status: "1_planned", name: "Trip #{idx}"})
      end

      {:ok, _view, html} = live(conn, ~p"/plans")

      assert html =~ "pc-pagination"
      assert html =~ "/plans?page=2"

      {:ok, _view, page_2_html} = live(conn, ~p"/plans?page=2")

      assert page_2_html =~ "pc-pagination"
      assert page_2_html =~ "/plans?page=1"
    end

    test "filters plans by destination search query", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      geonames_fixture()
      city = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

      matching_trip = trip_fixture(%{author_id: user.id, status: "1_planned", name: "Ideas list"})
      hidden_trip = trip_fixture(%{author_id: user.id, status: "1_planned", name: "No geo match"})

      {:ok, _destination} =
        Planning.create_destination(matching_trip, %{city_id: city.id, start_day: 0, end_day: 1})

      {:ok, _view, html} = live(conn, ~p"/plans?q=#{city.name}")

      assert html =~ matching_trip.name
      refute html =~ hidden_trip.name
    end

    test "keeps search query in pagination links", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      for idx <- 1..13 do
        trip_fixture(%{author_id: user.id, status: "1_planned", name: "Searchable #{idx}"})
      end

      {:ok, _view, html} = live(conn, ~p"/plans?q=Searchable")

      assert html =~ "q=Searchable"
      assert html =~ "page=2"
    end

    test "keeps current page and search query in trip links", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      for idx <- 1..13 do
        trip_fixture(%{author_id: user.id, status: "1_planned", name: "Searchable #{idx}"})
      end

      {:ok, _view, html} = live(conn, ~p"/plans?page=2&q=Searchable")

      assert html =~ "return_to=%2Fplans%3Fpage%3D2%26q%3DSearchable"
    end

    test "uses current user default currency for displayed budget", %{conn: conn} do
      user = user_fixture(%{default_currency: "USD"})
      conn = log_in_user(conn, user)

      trip = trip_fixture(%{author_id: user.id, status: "1_planned", currency: "EUR"})

      {:ok, _expense} =
        Planning.create_expense(trip, %{price: Money.new(:EUR, 100), name: "Budget item"})

      {:ok, _view, html} = live(conn, ~p"/plans")

      assert html =~ "$110.00"
      assert html =~ "€100.00"
    end

    test "renders highest-day country flags first for trips with multiple countries", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)

      geonames_fixture()
      berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      spain = country_fixture(%{iso: "ES"})
      paris = test_city(france, "Paris", "2988507")
      madrid = test_city(spain, "Madrid", "3117735")

      trip =
        trip_fixture(%{
          author_id: user.id,
          status: "1_planned",
          end_date: ~D[2023-06-19]
        })

      {:ok, _destination} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 7, end_day: 7})

      {:ok, _destination} =
        Planning.create_destination(trip, %{city_id: paris.id, start_day: 0, end_day: 3})

      {:ok, _destination} =
        Planning.create_destination(trip, %{city_id: madrid.id, start_day: 4, end_day: 6})

      {:ok, _view, html} = live(conn, ~p"/plans")

      doc = Floki.parse_document!(html)

      assert Floki.attribute(doc, "#trips-grid a[href^='/atlas/']", "href") == [
               "/atlas/FR",
               "/atlas/ES"
             ]
    end

    test "renders plans page when a trip has malformed cover data", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip =
        trip_fixture(%{author_id: user.id, status: "1_planned"})
        |> Ecto.Changeset.change(cover: %{file_name: nil, updated_at: DateTime.utc_now()})
        |> Repo.update!()

      {:ok, _view, html} = live(conn, ~p"/plans")

      assert html =~ trip.name
      assert html =~ "Travels"
    end
  end

  defp test_city(country, name, geonames_id) do
    region =
      region_fixture(country, %{
        name: "#{name} Region",
        name_ru: "#{name} Region",
        region_code: "R#{geonames_id}",
        geonames_id: "R#{geonames_id}"
      })

    city_fixture(country, region, %{
      name: name,
      name_ru: name,
      geonames_id: geonames_id
    })
  end
end
