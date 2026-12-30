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
  alias HamsterTravel.Planning.{Trip, TripCover}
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
      japan = country_fixture(%{iso: "JP"})

      tokyo =
        city_fixture(japan, region_fixture(japan, %{geonames_id: "1850144"}), %{
          name: "Tokyo",
          geonames_id: "1850147"
        })

      {:ok, _} = Accounts.create_visited_city(user, %{city_id: tokyo.id})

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

      planned_trip =
        trip_fixture(user, %{
          status: Trip.planned(),
          start_date: ~D[2026-04-01],
          end_date: ~D[2026-04-03]
        })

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
      assert has_element?(view, "#profile-continents [data-continent=EU] dd", "2")
      assert has_element?(view, "#profile-continents [data-continent=AS] dd", "1")
      assert has_element?(view, "#profile-country-list:not([open])")
      assert has_element?(view, "#profile-country-list [data-country-continent=EU] h3", "Europe")

      assert has_element?(
               view,
               "[data-country-continent=EU] a[data-country=FR][href='/atlas/FR']",
               france.name
             )

      assert has_element?(
               view,
               "[data-country-continent=EU] [data-country=DE]",
               berlin.country.name
             )

      assert has_element?(view, "[data-country-continent=AS] [data-country=JP]", japan.name)
      refute has_element?(view, "[data-country-continent=EU] [data-country=JP]")
      refute has_element?(view, "#profile-country-list [data-country-continent=AF]")
      stats = stats_map(html)

      assert stats["Total trips"] == "2"
      assert stats["Countries"] == "3"
      assert stats["Days on the road"] == Integer.to_string(expected_days)
      assert has_element?(view, "#profile-top-countries [data-place=DE]", "2 days")
      assert has_element?(view, "#profile-top-countries [data-place=FR]", "2 days")
      refute has_element?(view, "#profile-top-countries [data-place=JP]")
      assert has_element?(view, "#profile-top-cities [data-place='#{berlin.id}']", "2 days")

      assert has_element?(
               view,
               "#profile-top-countries [data-place=DE] a[href='/atlas/DE'] img[src='https://flagcdn.com/de.svg']"
             )

      assert has_element?(
               view,
               "#profile-top-countries [data-place=FR] img[src='https://flagcdn.com/fr.svg']"
             )

      assert has_element?(
               view,
               "#profile-top-cities [data-place='#{berlin.id}'] a[title='Germany'][href='/atlas/DE'] img"
             )

      refute has_element?(view, "#profile-top-cities [data-place='#{berlin.id}']", "Germany")
      refute has_element?(view, "#profile-top-cities [data-place='#{tokyo.id}']")

      assert has_element?(
               view,
               "#profile-country-list a[data-country=JP][href='/atlas/JP'][target='_blank']",
               japan.name
             )

      assert has_element?(
               view,
               "#profile-top-countries a[href='/atlas/FR'][target='_blank']",
               france.name
             )

      refute has_element?(view, "a[href^='/atlas/']:not([target='_blank'])")
    end

    test "shows completed trip spending only to the owner", %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{status: Trip.finished()})
      {:ok, _} = Planning.create_expense(trip, %{name: "Hotel", price: Money.new(:EUR, 250)})

      {:ok, owner_view, _} = live(log_in_user(conn, user), ~p"/profile")
      assert has_element?(owner_view, "#profile-total-spent dt", "Total spent")
      assert has_element?(owner_view, "#profile-total-spent dd", "250")

      viewer = user_fixture()
      {:ok, visitor_view, _} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")
      refute has_element?(visitor_view, "#profile-total-spent")
      refute render(visitor_view) =~ "Total spent"
      refute has_element?(visitor_view, "#profile-trip-budgets")
      refute has_element?(visitor_view, "#profile-item-costs")
      refute has_element?(visitor_view, "#profile-yearly-spending")
    end

    test "ranks hotel nights and activities with Booking.com links, correct flags and trip links",
         %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      paris = city_fixture(france, region_fixture(france))

      trip =
        trip_fixture(user, %{
          name: "Costly holiday",
          status: Trip.finished(),
          end_date: ~D[2023-06-21]
        })

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 2})

      {:ok, _} = Planning.create_destination(trip, %{city_id: paris.id, start_day: 3, end_day: 9})

      for index <- 1..6 do
        price = if index == 6, do: Money.new(:USD, 660), else: Money.new(:EUR, index * 30)

        link =
          case index do
            6 -> "https://www.booking.com/hotel/fr/paris-stay.html"
            5 -> "https://hotel.example/official?offer=weekend"
            _index -> nil
          end

        {:ok, _} =
          Planning.create_accommodation(trip, %{
            name: "Ranked hotel #{index}",
            link: link,
            start_day: 0,
            end_day: 2,
            expense: %{price: price, trip_id: trip.id}
          })

        {:ok, _} =
          Planning.create_activity(trip, %{
            name: "Ranked activity #{index}",
            day_index: 0,
            priority: 2,
            expense: %{price: Money.new(:EUR, index * 100), trip_id: trip.id}
          })
      end

      planned = trip_fixture(user, %{status: Trip.planned()})
      accommodation_fixture(%{trip_id: planned.id, name: "Unfinished luxury hotel"})
      activity_fixture(%{trip_id: planned.id, name: "Unfinished expensive activity"})
      {:ok, view, html} = live(log_in_user(conn, user), ~p"/profile")

      for group <- ["hotels", "activities"] do
        assert view
               |> element("#profile-top-#{group} ol")
               |> render()
               |> Floki.parse_fragment!()
               |> Floki.find("li")
               |> length() == 5
      end

      assert has_element?(view, "#profile-top-hotels li:first-child", "Ranked hotel 6")
      assert has_element?(view, "#profile-top-hotels li:first-child", "200.00")
      assert has_element?(view, "#profile-top-hotels li:first-child", "3 nights")

      assert has_element?(
               view,
               "#profile-top-hotels li:first-child a[href='https://www.booking.com/hotel/fr/paris-stay.html'][target='_blank']"
             )

      assert has_element?(
               view,
               "#profile-top-hotels li:first-child [data-hotel-country=FR] a[href='/atlas/FR']"
             )

      assert has_element?(view, "#profile-top-hotels li:nth-child(2) [data-hotel-country=DE]")

      assert has_element?(
               view,
               "#profile-top-hotels li:nth-child(2) a[href='https://hotel.example/official?offer=weekend']"
             )

      assert has_element?(view, "#profile-top-hotels li:nth-child(3)", "Ranked hotel 4")
      refute has_element?(view, "#profile-top-hotels li:nth-child(3) a:not([href^='/atlas/'])")
      refute has_element?(view, "#profile-top-hotels a[href*='booking.com/searchresults.html']")

      assert has_element?(view, "#profile-top-activities li:first-child", "Ranked activity 6")

      assert has_element?(
               view,
               "#profile-top-activities li:first-child a[href='/trips/#{trip.slug}?tab=activities']"
             )

      view |> element("#profile-item-costs-toggle") |> render_click()
      assert length(ranking_rows(view, "profile-top-hotels")) == 6
      assert length(ranking_rows(view, "profile-top-activities")) == 6

      refute html =~ "Unfinished luxury hotel"
      refute html =~ "Unfinished expensive activity"

      viewer = user_fixture()
      {:ok, visitor_view, html} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")
      refute has_element?(visitor_view, "#profile-item-costs")
      refute html =~ "Ranked hotel"
      refute html =~ "Ranked activity"
    end

    test "yearly charts retain empty years, count cross-year trips once and keep spending private",
         %{conn: conn} do
      user = user_fixture(%{default_currency: "USD"})

      first =
        trip_fixture(user, %{
          name: "Private winter trip",
          private: true,
          status: Trip.finished(),
          start_date: ~D[2023-12-31],
          end_date: ~D[2024-01-02]
        })

      last =
        trip_fixture(user, %{
          status: Trip.finished(),
          start_date: ~D[2025-02-01],
          end_date: ~D[2025-02-03]
        })

      {:ok, _} = Planning.create_expense(first, %{price: Money.new(:EUR, 100)})
      {:ok, _} = Planning.create_expense(last, %{price: Money.new(:USD, 220)})

      trip_fixture(user, %{
        status: Trip.planned(),
        start_date: ~D[2026-01-01],
        end_date: ~D[2026-01-03]
      })

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")
      trips = yearly_chart(view, "profile-yearly-trips")
      spending = yearly_chart(view, "profile-yearly-spending")

      assert trips["years"] == [2023, 2024, 2025]
      assert trips["totals"] == [1, 0, 1]
      assert trips["datasets"] |> hd() |> Map.fetch!("data") == [1, 0, 1]
      assert spending["years"] == trips["years"]
      assert spending["totals"] == [110.0, 0.0, 220.0]
      assert spending["currency"] == "USD"

      assert Enum.find(spending["datasets"], &(&1["key"] == "trip:#{first.id}"))["data"] == [
               110.0,
               0,
               0
             ]

      assert has_element?(view, "#profile-yearly-trips canvas[data-yearly-chart]")
      assert has_element?(view, "#profile-yearly-spending canvas[data-yearly-chart]")
      refute has_element?(view, "#profile-history details")

      viewer = user_fixture()
      {:ok, visitor_view, html} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")
      assert yearly_chart(visitor_view, "profile-yearly-trips")["totals"] == [1, 0, 1]
      refute has_element?(visitor_view, "#profile-yearly-spending")
      refute html =~ "Private winter trip"
    end

    test "renders five linked trips per budget ranking and compares daily costs separately", %{
      conn: conn
    } do
      user = user_fixture(%{default_currency: "EUR"})
      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      paris = city_fixture(france, region_fixture(france))

      trips =
        [1, 2, 10, 4, 2, 20, 7]
        |> Enum.with_index(1)
        |> Enum.map(fn {duration, index} ->
          trip =
            trip_fixture(user, %{
              name: "Budget trip #{index}",
              status: Trip.finished(),
              start_date: Date.add(~D[2026-01-01], index),
              end_date: Date.add(~D[2026-01-01], index + duration - 1)
            })

          {:ok, _} = Planning.create_expense(trip, %{price: Money.new(:EUR, index * 100)})

          {:ok, _} =
            Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 0})

          if index == 7 do
            {:ok, _} =
              Planning.create_destination(trip, %{city_id: paris.id, start_day: 1, end_day: 1})

            trip
            |> Ecto.Changeset.change(cover: %{file_name: "cover.jpg", updated_at: nil})
            |> Repo.update!()
          else
            trip
          end
        end)

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")

      for key <- [:most_expensive, :most_expensive_per_day] do
        assert view
               |> element("#profile-budget-#{key} ol")
               |> render()
               |> Floki.parse_fragment!()
               |> Floki.find("li")
               |> length() == 5
      end

      [_first, _second, _third, _fourth, fifth, _sixth, seventh] = trips

      refute has_element?(view, "#profile-budget-cheapest")

      assert has_element?(
               view,
               "#profile-budget-most_expensive li:first-child a[href='/trips/#{seventh.slug}']"
             )

      refute has_element?(view, "#profile-budget-cheapest_per_day")

      assert has_element?(
               view,
               "#profile-budget-most_expensive_per_day li:first-child a[href='/trips/#{fifth.slug}']"
             )

      assert has_element?(view, "#profile-budget-most_expensive_per_day li:first-child", "250.00")

      cover_url = TripCover.url({seventh.cover, seventh}, :card)

      assert has_element?(
               view,
               "#profile-budget-most_expensive li:first-child img[data-trip-cover][src='#{cover_url}']"
             )

      refute has_element?(view, "#profile-trip-budgets img[src^='https://flagcdn.com/']")

      assert has_element?(
               view,
               "#profile-budget-most_expensive_per_day li:first-child img[data-trip-cover][src^='/images/placeholder-']"
             )
    end

    test "expands both rankings per section to thirty and collapses back to five", %{conn: conn} do
      geonames_fixture()
      user = user_fixture(%{default_currency: "EUR"})

      HamsterTravel.Geo.Country
      |> Repo.all()
      |> Enum.sort_by(& &1.iso)
      |> Enum.take(31)
      |> Enum.with_index(1)
      |> Enum.each(fn {country, index} ->
        region = region_fixture(country, %{geonames_id: "region-#{index}"})

        city =
          city_fixture(country, region, %{geonames_id: "city-#{index}", name: "City #{index}"})

        date = Date.add(~D[2020-01-01], index * 3)

        trip =
          trip_fixture(user, %{
            name: "Ranking trip #{index}",
            status: Trip.finished(),
            start_date: date,
            end_date: Date.add(date, 1)
          })

        {:ok, _} =
          Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 1})

        {:ok, _} =
          Planning.create_accommodation(trip, %{
            name: "Ranking hotel #{index}",
            start_day: 0,
            end_day: 0,
            expense: %{price: Money.new(:EUR, index * 30), trip_id: trip.id}
          })

        {:ok, _} =
          Planning.create_activity(trip, %{
            name: "Ranking activity #{index}",
            day_index: 0,
            priority: 2,
            expense: %{price: Money.new(:EUR, index * 100), trip_id: trip.id}
          })
      end)

      sections = %{
        "profile-place-rankings" => ["profile-top-countries", "profile-top-cities"],
        "profile-trip-budgets" => [
          "profile-budget-most_expensive",
          "profile-budget-most_expensive_per_day"
        ],
        "profile-item-costs" => ["profile-top-hotels", "profile-top-activities"]
      }

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")

      assert length(
               view
               |> render()
               |> Floki.parse_fragment!()
               |> Floki.find("button[phx-click=toggle_ranking]")
             ) == 3

      for {section, rankings} <- sections do
        initial = Map.new(rankings, &{&1, ranking_rows(view, &1)})
        assert Enum.all?(initial, fn {_id, rows} -> length(rows) == 5 end)

        assert has_element?(
                 view,
                 "##{section}-heading + button[aria-expanded=false]",
                 "Show top 30"
               )

        view |> element("##{section}-toggle") |> render_click()

        for id <- rankings do
          expanded = ranking_rows(view, id)
          assert length(expanded) == 30
          assert Enum.take(expanded, 5) == initial[id]
        end

        assert has_element?(view, "##{section}-toggle[aria-expanded=true]", "Show top 5")

        for {_other_section, other_rankings} <- Map.delete(sections, section),
            id <- other_rankings,
            do: assert(length(ranking_rows(view, id)) == 5)

        view |> element("##{section}-toggle") |> render_click()
        for id <- rankings, do: assert(ranking_rows(view, id) == initial[id])
      end

      viewer = user_fixture()
      {:ok, visitor_view, _} = live(log_in_user(conn, viewer), ~p"/profiles/#{user.id}")
      visitor_view |> element("#profile-place-rankings-toggle") |> render_click()

      for id <- sections["profile-place-rankings"] do
        assert length(ranking_rows(visitor_view, id)) == 30
      end

      render_click(visitor_view, "toggle_ranking", %{"ranking" => "profile-item-costs"})
      refute has_element?(visitor_view, "#profile-item-costs")
      refute has_element?(visitor_view, "#profile-trip-budgets")
    end

    test "shows the section toggle when only one ranking has more than five entries", %{
      conn: conn
    } do
      geonames_fixture()
      user = user_fixture()
      country = country_fixture()
      region = region_fixture(country)
      trip = trip_fixture(user, %{status: Trip.finished()})

      for index <- 1..6 do
        city =
          city_fixture(country, region, %{geonames_id: "city-#{index}", name: "City #{index}"})

        {:ok, _} =
          Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 0})
      end

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")
      assert length(ranking_rows(view, "profile-top-countries")) == 1
      assert length(ranking_rows(view, "profile-top-cities")) == 5

      view |> element("#profile-place-rankings-toggle") |> render_click()

      assert length(ranking_rows(view, "profile-top-countries")) == 1
      assert length(ranking_rows(view, "profile-top-cities")) == 6
      assert has_element?(view, "#profile-place-rankings-toggle", "Show top 5")
    end

    test "shows a budget empty state when completed trips have no costs", %{conn: conn} do
      user = user_fixture()
      trip_fixture(user, %{status: Trip.finished()})
      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")

      assert has_element?(
               view,
               "#profile-trip-budgets",
               "No trip budgets available for comparison."
             )

      refute has_element?(view, "#profile-trip-budgets ol")
      refute has_element?(view, "button[phx-click=toggle_ranking]")
    end

    test "marks spending as incomplete when an expense cannot be converted", %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{status: Trip.finished()})
      {:ok, _} = Planning.create_expense(trip, %{price: Money.new(:JPY, 500)})

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/profile")
      assert has_element?(view, "#profile-total-spent dd", "Unavailable")
      assert has_element?(view, "#profile-total-spent", "Some expenses could not be converted.")
      chart = yearly_chart(view, "profile-yearly-spending")
      assert chart["totals"] == [nil]
      assert chart["partial"] == [true]
      assert chart["datasets"] == []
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
      refute has_element?(view, "#profile-total-spent")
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
      assert has_element?(view, "#profile-visited-city-#{visited_city.id} a[href='/atlas/DE']")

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

  defp yearly_chart(view, id) do
    view
    |> element("##{id}")
    |> render()
    |> Floki.parse_fragment!()
    |> Floki.attribute("data-chart")
    |> hd()
    |> Jason.decode!()
  end

  defp ranking_rows(view, id) do
    view
    |> element("##{id} ol")
    |> render()
    |> Floki.parse_fragment!()
    |> Floki.find("li")
  end

  defp stats_map(html) do
    html
    |> Floki.parse_document!()
    |> Floki.find("#profile-stats > div")
    |> Enum.reduce(%{}, fn stat, acc ->
      label =
        stat
        |> Floki.find("dt")
        |> Floki.text()
        |> String.trim()

      value =
        stat
        |> Floki.find("dd")
        |> Floki.text()
        |> String.trim()

      Map.put(acc, label, value)
    end)
  end
end
