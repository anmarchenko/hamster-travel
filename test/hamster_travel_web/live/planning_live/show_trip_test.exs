defmodule HamsterTravelWeb.Planning.ShowTripTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.{Trip, TripCover}
  alias HamsterTravel.Repo
  alias HamsterTravelWeb.Cldr

  defmodule PdfRenderer do
    @behaviour HamsterTravelWeb.TripPdf.Renderer

    @impl true
    def render(_html, _opts), do: {:ok, "%PDF-async-test"}
  end

  describe "Show trip page" do
    test "shows typical hotel night and refreshes it after expense edits",
         %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{currency: "EUR"})

      hotel =
        accommodation_fixture(%{
          trip_id: trip.id,
          start_day: 0,
          end_day: 1,
          expense: %{price: Money.new(:EUR, 200), trip_id: trip.id}
        })

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=budget")
      assert has_element?(view, "#trip-financial-report dt", "Typical hotel night")
      refute has_element?(view, "#trip-financial-report dt", "Budget items")
      assert has_element?(view, "#trip-financial-report dl > div:last-child dd", "€100.00")

      {:ok, _expense} = Planning.update_expense(hotel.expense, %{price: Money.new(:EUR, 600)})
      assert_eventually_contains(view, "€300.00")
      assert has_element?(view, "#trip-financial-report dl > div:last-child dd", "€300.00")

      {:ok, _hotel} = Planning.delete_accommodation(hotel)
      assert_eventually_contains(view, "—")
      assert has_element?(view, "#trip-financial-report dl > div:last-child dd", "—")
    end

    test "shows the full budget on every tab, tab subtotals, and a collapsed live financial report",
         %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{currency: "EUR"})

      accommodation_fixture(%{
        trip_id: trip.id,
        expense: %{price: Money.new(:EUR, 100), trip_id: trip.id}
      })

      transfer_fixture(%{
        trip_id: trip.id,
        expense: %{price: Money.new(:EUR, 50), trip_id: trip.id}
      })

      activity =
        activity_fixture(%{
          trip_id: trip.id,
          day_index: 10,
          expense: %{price: Money.new(:EUR, 25), trip_id: trip.id}
        })

      food = Planning.get_food_budget_category!(trip)

      {:ok, _food} =
        Planning.update_budget_category(food, %{estimated_expense: %{price: Money.new(:EUR, 200)}})

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")

      for tab <- ~w(itinerary activities budget notes) do
        refute has_element?(view, "#trip-tab-panel-#{tab} [data-trip-budget]", "Full trip budget")
        assert has_element?(view, "#trip-tab-panel-#{tab} [data-trip-budget]", "€375.00")
      end

      assert has_element?(view, "#trip-tab-panel-itinerary [data-tab-budget]", "€150.00")
      assert has_element?(view, "#trip-tab-panel-activities [data-tab-budget]", "€25.00")
      assert has_element?(view, "details#trip-financial-report:not([open])")
      assert has_element?(view, "#trip-financial-report dd", "€375.00")
      assert has_element?(view, "#trip-financial-report li", "€200.00")
      assert has_element?(view, "#trip-financial-report dt", "Estimated spending")
      refute has_element?(view, "#trip-financial-report table")
      refute render(view) =~ "Totals and largest expenses include"
      refute render(view) =~ "The daily average covers the full trip duration"

      assert has_element?(
               view,
               "#trip-financial-report canvas[aria-label*='Food: planned €200.00, actual €0.00']"
             )

      {:ok, actual} =
        Planning.create_budget_category_actual_expense(food, %{price: Money.new(:EUR, 30)})

      assert_eventually_contains(view, "€30.00")
      assert has_element?(view, "#trip-financial-report dd", "€375.00")
      assert has_element?(view, "#trip-tab-panel-notes [data-trip-budget]", "€375.00")

      {:ok, _expense} = Planning.update_expense(activity.expense, %{price: Money.new(:EUR, 45)})
      assert_eventually_contains(view, "€395.00")
      assert has_element?(view, "#trip-tab-panel-activities [data-tab-budget]", "€45.00")
      assert has_element?(view, "#trip-financial-report dd", "€395.00")

      {:ok, _expense} = Planning.delete_budget_category_actual_expense(actual)
      assert_eventually_contains(view, "€0.00")
      assert has_element?(view, "#trip-financial-report dd", "€395.00")
    end

    test "uses category estimates while planning and reconciled category totals after finishing",
         %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{currency: "EUR"})
      food = Planning.get_food_budget_category!(trip)

      {:ok, _food} =
        Planning.update_budget_category(food, %{estimated_expense: %{price: Money.new(:EUR, 100)}})

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=budget")
      assert has_element?(view, "#trip-financial-report dt", "Estimated spending")
      assert has_element?(view, "#trip-financial-report dd", "€100.00")
      assert has_element?(view, "#trip-financial-report li", "Category estimate")

      {:ok, _expense} =
        Planning.create_budget_category_actual_expense(food, %{price: Money.new(:EUR, 20)})

      {:ok, _trip} = Planning.update_trip(trip, %{status: Trip.finished()})

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=budget")
      assert has_element?(view, "#trip-financial-report dt", "Total spending")
      assert has_element?(view, "#trip-financial-report dd", "€20.00")
      assert has_element?(view, "#trip-financial-report canvas[aria-label='Food: €20.00']")
      refute has_element?(view, "#trip-financial-report li", "Category estimate")
    end

    test "prioritizes home and destination currencies across trip expense forms", %{conn: conn} do
      user = user_fixture(%{default_currency: "EUR"})
      trip = trip_fixture(user, %{currency: "CHF"})
      geonames_fixture()
      country = country_fixture(%{iso: "TH"})
      region = region_fixture(country)
      city = city_fixture(country, region)

      {:ok, destination} =
        Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 2})

      day_expense_fixture(%{
        trip_id: trip.id,
        day_index: 0,
        expense: %{price: Money.new(:CHF, 10), name: "Transport card", trip_id: trip.id}
      })

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")

      for {tab, type, id} <- [
            {"itinerary", "transfer", "transfer-new-0"},
            {"itinerary", "accommodation", "accommodation-new-0"},
            {"activities", "activity", "activity-new-0"},
            {"budget", "day-expense", "day-expense-new-0"},
            {"budget", "budget-category", "budget-category-new-#{trip.id}"}
          ] do
        render_click(view, "show_trip_tab", %{"tab" => tab})
        send(view.pid, {:open_form, "new", type, id})

        options =
          view
          |> render()
          |> Floki.parse_document!()
          |> Floki.find("select[name$='[currency]'] option")

        assert Enum.take(Floki.attribute(options, "value"), 4) == ["EUR", "THB", "USD", "GBP"],
               "Unexpected currency options in #{type} form"

        assert Floki.attribute(Floki.find(options, "[selected]"), "value") == ["CHF"]
        send(view.pid, :close_form)
        render(view)
      end

      # Removing a destination should update the order without reloading the page.
      {:ok, _destination} = Planning.delete_destination(destination)
      render_click(view, "show_trip_tab", %{"tab" => "activities"})
      send(view.pid, {:open_form, "new", "activity", "activity-new-0"})

      currencies =
        view
        |> render()
        |> Floki.parse_document!()
        |> Floki.find("select[name$='[currency]'] option")
        |> Floki.attribute("value")

      assert Enum.take(currencies, 3) == ["EUR", "USD", "GBP"]
    end

    test "renders trip page with empty trip and known dates", %{conn: conn} do
      # Arrange
      # Create a user and log them in
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create an empty trip
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act
      # Visit the trip page
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # Assert the page renders successfully and displays the trip name
      assert html =~ trip.name

      # Verify copy button is displayed
      assert html =~ "Make a copy"

      assert has_element?(
               view,
               "header #trip-actions button[phx-click='export_pdf'][aria-label='Export to PDF']"
             )

      # Verify that the tabs are rendered
      assert has_element?(view, "button[role='tab']", "Transfers and hotels")
      assert has_element?(view, "button[role='tab']", "Activities")
      assert has_element?(view, "button[role='tab']", "Budget")
      assert has_element?(view, "button[role='tab']", "Notes")

      # Verify that the itinerary tab is active by default
      assert has_element?(view, "button.pc-tab__underline--is-active", "Transfers and hotels")

      # Verify that dates are displayed
      assert html =~ "12.06 - 14.06.2023"
      assert html =~ Cldr.date_with_weekday(trip.start_date)
      assert html =~ Cldr.date_with_weekday(trip.end_date)
    end

    test "exports trip PDF asynchronously and pushes a browser download", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      encoded_pdf = Base.encode64("%PDF-async-test")

      with_pdf_renderer(PdfRenderer, fn ->
        {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

        html =
          view
          |> element("button[phx-click='export_pdf'][aria-label='Export to PDF']")
          |> render_click()

        assert html =~ "Preparing PDF"

        assert_push_event(
          view,
          "download-pdf",
          %{
            filename: filename,
            content_type: "application/pdf",
            data: ^encoded_pdf
          },
          2_000
        )

        assert filename =~ "#{trip.slug}-plan-"
        assert filename =~ ".pdf"
      end)
    end

    test "renders full years in header when trip dates cross year", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip =
        trip_fixture(%{
          author_id: user.id,
          start_date: ~D[2025-12-31],
          end_date: ~D[2026-01-02]
        })

      {:ok, _view, html} = live(conn, ~p"/trips/#{trip.slug}")

      assert html =~ "31.12.2025 - 02.01.2026"
    end

    test "eagerly renders accessible tab panels and switches them with client-first JS", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      assert has_element?(view, "#trip-offline-header[data-offline-lock]")

      for tab <- ~w(itinerary activities budget notes) do
        assert has_element?(
                 view,
                 "#trip-tab-#{tab}[role='tab'][aria-controls='trip-tab-panel-#{tab}'][data-offline-local]"
               )

        assert has_element?(view, "#mobile-trip-tab-#{tab}[data-offline-local]")

        assert has_element?(
                 view,
                 "#trip-tab-panel-#{tab}[role='tabpanel'][aria-labelledby='trip-tab-#{tab}'][data-offline-lock]"
               )
      end

      assert has_element?(view, "#trip-tab-itinerary[aria-selected='true']")
      refute has_element?(view, "#trip-tab-panel-itinerary.hidden")
      assert has_element?(view, "#trip-tab-panel-activities.hidden")
      assert has_element?(view, "#trip-tab-panel-budget.hidden")
      assert has_element?(view, "#trip-tab-panel-notes.hidden")

      [click_commands] =
        html
        |> Floki.parse_document!()
        |> Floki.find("#trip-tab-activities")
        |> Floki.attribute("phx-click")
        |> Enum.map(&Jason.decode!/1)

      assert [["add_class", _add_options], ["remove_class", _remove_options] | _rest] =
               click_commands

      assert ["push", %{"event" => "show_trip_tab", "value" => %{"tab" => "activities"}}] =
               List.last(click_commands)

      view
      |> element("#trip-tab-activities")
      |> render_click()

      assert_patch(
        view,
        "/trips/#{trip.slug}?tab=activities&return_to=#{URI.encode_www_form("/drafts")}",
        100
      )

      assert has_element?(
               view,
               "#trip-tab-activities[aria-selected='true'].pc-tab__underline--is-active"
             )

      assert has_element?(view, "#trip-tab-itinerary[aria-selected='false']")
      assert has_element?(view, "#trip-tab-panel-itinerary.hidden")
      refute has_element?(view, "#trip-tab-panel-activities.hidden")
      assert has_element?(view, "#trip-tab-panel-budget.hidden")
      assert has_element?(view, "#trip-tab-panel-notes.hidden")
    end

    test "uses return_to for mobile back and trip actions", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "1_planned"})

      return_to = "/plans?page=2&q=Searchable"
      encoded_return_to = URI.encode_www_form(return_to)

      {:ok, _view, html} = live(conn, "/trips/#{trip.slug}?return_to=#{encoded_return_to}")

      assert html =~ ~s(href="/plans?page=2&amp;q=Searchable")

      assert html =~
               ~s(href="/trips/#{trip.slug}/edit?return_to=%2Fplans%3Fpage%3D2%26q%3DSearchable")

      assert html =~
               ~s(href="/trips/new?copy=#{trip.id}&amp;return_to=%2Fplans%3Fpage%3D2%26q%3DSearchable")
    end

    test "ignores unsafe return_to values", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "1_planned"})

      unsafe_return_to = URI.encode_www_form("https://example.com/plans?page=2")

      {:ok, _view, html} = live(conn, "/trips/#{trip.slug}?return_to=#{unsafe_return_to}")

      assert html =~ ~s(href="/plans")
      refute html =~ "example.com"
    end

    test "hides empty mobile itinerary section headers but keeps add links", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      section_headers =
        html
        |> Floki.parse_document!()
        |> Floki.find("#trip-itinerary .text-xs.font-semibold.uppercase")

      assert section_headers == []
      assert has_element?(view, "#trip-itinerary a", "Add city")
      assert has_element?(view, "#trip-itinerary a", "Add transfer")
      assert has_element?(view, "#trip-itinerary a", "Add accommodation")
    end

    test "shows mobile itinerary section header when section has items", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      transfer_fixture(%{trip_id: trip.id, day_index: 0, vessel_number: "ICE 123"})

      {:ok, _view, html} = live(conn, ~p"/trips/#{trip.slug}")

      header_text =
        html
        |> Floki.parse_document!()
        |> Floki.find("#trip-itinerary .text-xs.font-semibold.uppercase")
        |> Floki.text(sep: " ")

      assert header_text =~ "Transfers"
    end

    test "shows cover upload dropzone for editors", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      assert has_element?(view, "form#cover-upload-form")
      assert has_element?(view, "[data-cover-dropzone]")
    end

    test "replaces a cover with an HEIC above the old 8 MB limit", %{conn: conn} do
      user = user_fixture()
      trip = trip_fixture(user, %{})

      trip =
        trip
        |> Ecto.Changeset.change(
          cover: %{
            file_name: "IMG_0123.HEIC",
            updated_at: NaiveDateTime.add(NaiveDateTime.utc_now(:second), 60)
          }
        )
        |> Repo.update!()

      previous_url = TripCover.url({trip.cover, trip}, :hero)
      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")

      cover =
        file_input(view, "#cover-upload-form", :cover, [
          %{name: "IMG_0123.HEIC", content: :binary.copy(<<0>>, 8_000_001)}
        ])

      refute render_upload(cover, "IMG_0123.HEIC") =~ "Cover updated."
      refute has_element?(view, "#cover-upload-form label", "Change cover")

      updated_trip = Planning.get_trip!(trip.id)
      assert updated_trip.cover.file_name == "IMG_0123.HEIC"
      updated_url = TripCover.url({updated_trip.cover, updated_trip}, :hero)
      assert updated_url != previous_url
      assert has_element?(view, ~s(img[data-cover-image][src="#{updated_url}"]))
    end

    test "renders cover image when trip has a cover", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      trip =
        trip
        |> Ecto.Changeset.change(%{
          cover: %{file_name: "cover.jpg", updated_at: DateTime.utc_now()}
        })
        |> Repo.update!()

      {:ok, _view, html} = live(conn, ~p"/trips/#{trip.slug}")

      assert html =~ TripCover.url({trip.cover, trip}, :hero)
    end

    test "deletes trip from the trip page", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)

      {:ok, trip} =
        Planning.create_trip(
          %{
            name: "Delete me",
            dates_unknown: false,
            start_date: ~D[2023-06-12],
            end_date: ~D[2023-06-14],
            currency: "EUR",
            status: "1_planned",
            private: false,
            people_count: 2
          },
          user
        )

      # Act
      return_to = "/plans?page=2&q=Delete"

      {:ok, view, _html} =
        live(conn, "/trips/#{trip.slug}?return_to=#{URI.encode_www_form(return_to)}")

      view
      |> element("[phx-click='delete_trip']")
      |> render_click()

      # Assert
      assert_redirect(view, return_to)
      assert Planning.get_trip(trip.id) == nil
    end

    test "hides delete button for non-authors", %{conn: conn} do
      # Arrange
      author = user_fixture()
      other_user = user_fixture()
      conn = log_in_user(conn, other_user)

      {:ok, trip} =
        Planning.create_trip(
          %{
            name: "Shared trip",
            dates_unknown: false,
            start_date: ~D[2023-06-12],
            end_date: ~D[2023-06-14],
            currency: "EUR",
            status: "1_planned",
            private: false,
            people_count: 2
          },
          author
        )

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      refute has_element?(view, "[phx-click='delete_trip']")
    end

    test "does not render trip items as draggable for non-participants", %{conn: conn} do
      author = user_fixture()
      other_user = user_fixture()
      conn = log_in_user(conn, other_user)

      {:ok, trip} =
        Planning.create_trip(
          %{
            name: "Readonly shared trip",
            dates_unknown: false,
            start_date: ~D[2023-06-12],
            end_date: ~D[2023-06-14],
            currency: "EUR",
            status: "1_planned",
            private: false,
            people_count: 2
          },
          author
        )

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      hamburg = Geo.find_city_by_geonames_id("2911298")

      {:ok, transfer} =
        Planning.create_transfer(trip, %{
          transport_mode: "train",
          departure_city_id: berlin.id,
          arrival_city_id: hamburg.id,
          departure_time: "08:00",
          arrival_time: "12:00",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 8900), name: "Train ticket", trip_id: trip.id}
        })

      {:ok, _activity} =
        Planning.create_activity(trip, %{
          name: "Museum",
          day_index: 0,
          priority: 2,
          expense: %{price: Money.new(:EUR, 2000), name: "Museum ticket", trip_id: trip.id}
        })

      {:ok, _day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Coffee",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 500), name: "Coffee", trip_id: trip.id}
        })

      {:ok, itinerary_view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      assert has_element?(itinerary_view, "#trip-itinerary[data-can-edit='false']")
      refute has_element?(itinerary_view, ".draggable-transfer")

      html =
        render_hook(itinerary_view, "move_transfer", %{
          "transfer_id" => to_string(transfer.id),
          "new_day_index" => 1
        })

      assert html =~ "Only trip participants can edit this trip."
      refute html =~ "Failed to move transfer"

      {:ok, activities_view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      assert has_element?(activities_view, "#activities-#{trip.id}[data-can-edit='false']")
      refute has_element?(activities_view, ".draggable-activity")
      refute has_element?(activities_view, "button[aria-label='Move to day']")
      refute has_element?(activities_view, "[data-activity-day-picker]")
      refute has_element?(activities_view, ".draggable-day-expense")
    end

    test "renders trip page with empty trip and unknown dates", %{conn: conn} do
      # Arrange
      # Create a user and log them in
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create an empty trip
      trip =
        trip_fixture(%{
          name: "Venice idea",
          author_id: user.id,
          status: "0_draft",
          dates_unknown: true,
          start_date: nil,
          end_date: nil,
          duration: 2
        })

      # Act
      # Visit the trip page
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # Assert the page renders successfully and displays the trip name
      assert html =~ trip.name

      # Verify that the tabs are rendered
      assert has_element?(view, "button[role='tab']", "Transfers and hotels")
      assert has_element?(view, "button[role='tab']", "Activities")
      assert has_element?(view, "button[role='tab']", "Budget")
      assert has_element?(view, "button[role='tab']", "Notes")

      # Verify that the itinerary tab is active by default
      assert has_element?(view, "button.pc-tab__underline--is-active", "Transfers and hotels")

      # Verify that dates are displayed
      assert html =~ "Day 1"
      assert html =~ "Day 2"
      refute html =~ "Day 3"
    end

    test "renders trip page with destinations", %{conn: conn} do
      # Arrange
      # Create a user and log them in
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create an empty trip
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      destination = destination_fixture(%{trip_id: trip.id, start_day: 0, end_day: 1})
      destination = Map.put(destination, :city, Geo.get_city!(destination.city_id))

      # Act
      # Visit the trip page
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # Assert the page renders successfully and displays the trip name
      assert html =~ trip.name

      # Verify that the tabs are rendered
      assert has_element?(view, "button[role='tab']", "Transfers and hotels")
      assert has_element?(view, "button[role='tab']", "Activities")
      assert has_element?(view, "button[role='tab']", "Budget")
      assert has_element?(view, "button[role='tab']", "Notes")

      # Verify that the itinerary tab is active by default
      assert has_element?(view, "button.pc-tab__underline--is-active", "Transfers and hotels")

      # Verify that destination is present
      assert html =~ destination.city.name

      {:ok, _view, activities_html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      assert activities_html =~ "flex flex-col gap-y-1 sm:flex-row sm:gap-x-4 sm:gap-y-0"
    end

    test "edits only the clicked copy of a multi-day destination", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})
      destination = destination_fixture(%{trip_id: trip.id, start_day: 0, end_day: 2})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("#trip-itinerary tbody tr:first-child td:nth-child(2) button[phx-click='edit']")
      |> render_click()

      assert has_element?(
               view,
               "form#destination-form-destination-itinerary-#{destination.id}-day-0"
             )

      refute has_element?(
               view,
               "form#destination-form-destination-itinerary-#{destination.id}-day-1"
             )

      assert view
             |> render()
             |> Floki.parse_document!()
             |> Floki.find("#trip-tab-panel-itinerary form[id^='destination-form-']")
             |> length() == 1
    end

    test "shows destination form when clicking add destination link", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      # Click the first "Add city" link in the first row
      view
      |> element("tr:first-child td a", "Add city")
      |> render_click()

      # Assert
      # Verify the form appears with its components
      assert has_element?(view, "form#destination-form-new-destination-new-0")
      assert has_element?(view, "label", "City")
      assert has_element?(view, "label", "Date range")
      assert has_element?(view, "button", "Save")
      assert has_element?(view, "button", "Cancel")
    end

    test "renders activities tab when selected", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Assert
      assert has_element?(view, "#activities-#{trip.id}")
    end

    test "budget tab groups existing source expenses and edits source amounts only", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, accommodation} =
        Planning.create_accommodation(trip, %{
          name: "Grand Hotel Vienna",
          start_day: 0,
          end_day: 1,
          expense: %{price: Money.new(:EUR, 20), name: "Hotel", trip_id: trip.id}
        })

      {:ok, zero_accommodation} =
        Planning.create_accommodation(trip, %{
          name: "Free couch",
          start_day: 1,
          end_day: 1,
          expense: %{price: Money.new(:EUR, 0), name: "Free couch", trip_id: trip.id}
        })

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      hamburg = Geo.find_city_by_geonames_id("2911298")

      {:ok, transfer} =
        Planning.create_transfer(trip, %{
          transport_mode: "train",
          departure_city_id: berlin.id,
          arrival_city_id: hamburg.id,
          departure_time: "08:00",
          arrival_time: "12:00",
          vessel_number: "ICE 123",
          carrier: "DB",
          day_index: 1,
          expense: %{price: Money.new(:EUR, 30), name: "Train", trip_id: trip.id}
        })

      {:ok, zero_transfer} =
        Planning.create_transfer(trip, %{
          transport_mode: "bus",
          departure_city_id: hamburg.id,
          arrival_city_id: berlin.id,
          departure_time: "14:00",
          arrival_time: "18:00",
          vessel_number: "FREE 1",
          carrier: "ZeroBus",
          day_index: 1,
          expense: %{price: Money.new(:EUR, 0), name: "Free bus", trip_id: trip.id}
        })

      {:ok, activity} =
        Planning.create_activity(trip, %{
          name: "Museum",
          day_index: 1,
          priority: 2,
          expense: %{price: Money.new(:EUR, 40), name: "Museum", trip_id: trip.id}
        })

      {:ok, zero_activity} =
        Planning.create_activity(trip, %{
          name: "Free walking tour",
          day_index: 0,
          priority: 2,
          expense: %{price: Money.new(:EUR, 0), name: "Free walking tour", trip_id: trip.id}
        })

      {:ok, _zero_day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Free water",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 0), name: "Free water", trip_id: trip.id}
        })

      {:ok, day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Snacks",
          day_index: 1,
          expense: %{price: Money.new(:EUR, 50), name: "Snacks", trip_id: trip.id}
        })

      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      assert has_element?(view, "#budget-#{trip.id}")
      refute has_element?(view, "#budget-outside-trip-duration")

      budget_section_headers =
        html
        |> Floki.parse_document!()
        |> Floki.find("#budget-#{trip.id} .text-xs.font-semibold.uppercase")
        |> Enum.map(&(Floki.text(&1) |> String.trim()))

      assert "Hotels" in budget_section_headers
      assert "Transfers" in budget_section_headers
      assert "Activities" in budget_section_headers
      assert Enum.count(budget_section_headers, &(&1 == "Day expenses")) == 1
      assert html =~ "Hotels"
      assert html =~ "Grand Hotel Vienna, Day 1-2"
      budget_text = panel_text(html, "#trip-tab-panel-budget")

      refute budget_text =~ "Free couch"
      assert html =~ "Transfers"
      assert html =~ "Berlin → Hamburg, DB ICE 123"
      assert html =~ "Activities"
      assert html =~ "Museum"
      refute budget_text =~ "Hamburg → Berlin, ZeroBus FREE 1"
      refute budget_text =~ "Free walking tour"
      refute budget_text =~ "Free water"
      assert html =~ "Day expenses"
      assert html =~ "Snacks"

      day_heading = "#budget-#{trip.id} .text-xl.font-semibold.py-2"

      for day_index <- 0..(trip.duration - 1) do
        date = Cldr.date_with_weekday(Date.add(trip.start_date, day_index))
        assert has_element?(view, day_heading, date)
        assert has_element?(view, "#day-expense-new-#{day_index} a", "Add expense")
      end

      refute has_element?(view, "#budget-#{trip.id} a", "Add accommodation")
      refute has_element?(view, "#budget-#{trip.id} a", "Add transfer")
      refute has_element?(view, "#budget-#{trip.id} a", "Add activity")

      refute has_element?(
               view,
               "#budget-expense-hotel-#{accommodation.expense.id} [phx-click='delete']"
             )

      refute has_element?(view, "#budget-expense-hotel-#{zero_accommodation.expense.id}")

      assert has_element?(
               view,
               "#budget-expense-hotel-#{accommodation.expense.id} [class*='flex-1'] [phx-click='edit']"
             )

      refute has_element?(
               view,
               "#budget-expense-hotel-#{accommodation.expense.id} [class*='sm:w-44'] [phx-click='edit']"
             )

      refute has_element?(
               view,
               "#budget-expense-transfer-#{transfer.expense.id} [phx-click='delete']"
             )

      refute has_element?(view, "#budget-expense-transfer-#{zero_transfer.expense.id}")

      refute has_element?(
               view,
               "#budget-expense-activity-#{activity.expense.id} [phx-click='delete']"
             )

      refute has_element?(view, "#budget-expense-activity-#{zero_activity.expense.id}")

      assert has_element?(view, "[data-day-expense-id='#{day_expense.id}'] [phx-click='delete']")

      assert has_element?(
               view,
               "[data-day-expense-id='#{day_expense.id}'] [class*='flex-1'] [phx-click='delete']"
             )

      refute has_element?(
               view,
               "[data-day-expense-id='#{day_expense.id}'] [class*='sm:w-44'] [phx-click='delete']"
             )

      Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")

      view
      |> element("#budget-expense-hotel-#{accommodation.expense.id} [phx-click='edit']")
      |> render_click()

      assert has_element?(view, "form#budget-expense-form-hotel-#{accommodation.expense.id}")
      refute render(view) =~ "Address"

      view
      |> form("form#budget-expense-form-hotel-#{accommodation.expense.id}", %{
        expense: %{price: %{amount: "25.00", currency: "EUR"}}
      })
      |> render_submit()

      assert_receive {[:accommodation, :updated], %{value: updated_accommodation}}
      assert updated_accommodation.id == accommodation.id
      assert updated_accommodation.expense.price == Money.new(:EUR, "25.00")

      updated_expense = Planning.get_expense!(accommodation.expense.id)
      assert updated_expense.price == Money.new(:EUR, "25.00")
      assert_eventually_contains(view, "€145.00")

      view
      |> element("#budget-expense-transfer-#{transfer.expense.id} [phx-click='edit']")
      |> render_click()

      view
      |> form("form#budget-expense-form-transfer-#{transfer.expense.id}", %{
        expense: %{price: %{amount: "35.00", currency: "EUR"}}
      })
      |> render_submit()

      assert_receive {[:transfer, :updated], %{value: updated_transfer}}
      assert updated_transfer.id == transfer.id
      assert updated_transfer.expense.price == Money.new(:EUR, "35.00")
      assert_eventually_contains(view, "€150.00")

      view
      |> element("#budget-expense-activity-#{activity.expense.id} [phx-click='edit']")
      |> render_click()

      view
      |> form("form#budget-expense-form-activity-#{activity.expense.id}", %{
        expense: %{price: %{amount: "45.00", currency: "EUR"}}
      })
      |> render_submit()

      assert_receive {[:activity, :updated], %{value: updated_activity}}
      assert updated_activity.id == activity.id
      assert updated_activity.expense.price == Money.new(:EUR, "45.00")
      assert_eventually_contains(view, "€155.00")

      view
      |> element("[data-day-expense-id='#{day_expense.id}'] [phx-click='edit']")
      |> render_click()

      view
      |> form("form[id*='day-expense-form-#{day_expense.id}']", %{
        day_expense: %{
          name: "Snacks",
          day_index: "1",
          expense: %{
            id: day_expense.expense.id,
            price: %{amount: "55.00", currency: "EUR"}
          }
        }
      })
      |> render_submit()

      assert_receive {[:day_expense, :updated], %{value: updated_day_expense}}
      assert updated_day_expense.id == day_expense.id
      assert updated_day_expense.expense.price == Money.new(:EUR, "55.00")
      assert_eventually_contains(view, "€160.00")
    end

    test "creates, edits, and deletes budget categories from the budget tab", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      view
      |> element("#budget-category-new-#{trip.id} button", "Add category")
      |> render_click()

      assert has_element?(view, "form[id^='budget-category-form-']")

      view
      |> form("form[id^='budget-category-form-']", %{
        budget_category: %{
          name: "Souvenirs",
          estimated_expense: %{price: %{amount: "75.00", currency: "EUR"}}
        }
      })
      |> render_submit()

      category =
        trip
        |> Planning.list_budget_categories()
        |> Enum.find(&(&1.name == "Souvenirs"))

      assert category.name == "Souvenirs"
      assert category.estimated_expense.price == Money.new(:EUR, "75.00")
      assert has_element?(view, "#budget-category-#{category.id}", "Souvenirs")
      assert_eventually_contains(view, "€75.00")

      view
      |> element("#budget-category-#{category.id} [phx-click='edit']")
      |> render_click()

      view
      |> form("#budget-category-form-budget-category-form-#{category.id}", %{
        budget_category: %{
          name: "Shopping",
          estimated_expense: %{price: %{amount: "90.00", currency: "EUR"}}
        }
      })
      |> render_submit()

      category = Planning.get_budget_category!(category.id)
      assert category.name == "Shopping"
      assert category.estimated_expense.price == Money.new(:EUR, "90.00")
      assert has_element?(view, "#budget-category-#{category.id}", "Shopping")
      assert_eventually_contains(view, "€90.00")

      view
      |> element("#budget-category-#{category.id} [phx-click='delete']")
      |> render_click()

      assert [food_category] = Planning.list_budget_categories(trip)
      assert food_category.name == "Food"
      refute has_element?(view, "#budget-category-#{category.id}")
    end

    test "edits the precreated food category and records actual expenses inline", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})
      category = Planning.get_food_budget_category!(trip)

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      view
      |> element("#budget-category-#{category.id} [phx-click='edit']")
      |> render_click()

      assert has_element?(view, "label", "Price per day per person")
      assert has_element?(view, "label", "Days")
      assert has_element?(view, "label", "People")

      assert has_element?(
               view,
               "input[name='budget_category[food_setting][days_count]'][value='3']"
             )

      assert has_element?(
               view,
               "input[name='budget_category[food_setting][people_count]'][value='2']"
             )

      view
      |> form("#budget-category-form-budget-category-form-#{category.id}", %{
        budget_category: %{
          estimation_mode: "per_day",
          food_setting: %{
            price_per_day: %{amount: "10.00", currency: "EUR"},
            days_count: "3",
            people_count: "2"
          }
        }
      })
      |> render_submit()

      category = Planning.get_food_budget_category!(trip)

      assert category.estimated_expense.price == Money.new(:EUR, "60.00")
      assert category.food_setting.price_per_day == Money.new(:EUR, "10.00")
      assert_eventually_contains(view, "€60.00")

      sheet = element(view, "#budget-expense-sheet-#{category.id}")

      render_hook(sheet, "expense_sheet_save", %{
        mode: "add",
        tail: nil,
        cells: [%{amount: "30.00", currency: "EUR"}]
      })

      category = Planning.get_budget_category!(category.id)
      assert [actual_expense] = category.actual_expenses
      assert actual_expense.price == Money.new(:EUR, "30.00")
      assert category.estimated_expense.price == Money.new(:EUR, "60.00")
      progress = "#budget-category-spending-#{category.id}"
      assert has_element?(view, progress, "€30.00")
      assert has_element?(view, "#{progress} svg title", "50.00%")

      view
      |> element("#budget-category-#{category.id} [phx-click='recalculate']")
      |> render_click()

      category = Planning.get_budget_category!(category.id)
      assert category.estimated_expense.price == Money.new(:EUR, "30.00")
      assert category.food_setting.price_per_day == Money.new(:EUR, "5.00")
      refute has_element?(view, progress)
      assert has_element?(view, "#budget-category-#{category.id} .hero-arrow-path-solid")

      target = %{id: to_string(actual_expense.id), expected: "30.00", expected_currency: "EUR"}

      render_hook(sheet, "expense_sheet_save", %{
        mode: "edit",
        cells: [Map.merge(target, %{amount: "80.00", currency: "EUR"})]
      })

      category = Planning.get_budget_category!(category.id)
      assert [updated_actual_expense] = category.actual_expenses
      assert updated_actual_expense.price == Money.new(:EUR, "80.00")
      assert category.estimated_expense.price == Money.new(:EUR, "80.00")
      assert_eventually_contains(view, "€80.00")

      render_hook(sheet, "expense_sheet_save", %{
        mode: "edit",
        cells: [Map.merge(target, %{expected: "80.00", amount: "0,00", currency: "EUR"})]
      })

      category = Planning.get_budget_category!(category.id)
      assert category.actual_expenses == []
      assert Money.equal?(category.estimated_expense.price, Money.new(:EUR, 0))
      assert category.recalculated
      assert has_element?(view, "#budget-category-#{category.id} .hero-arrow-path-solid")
      refute has_element?(view, "#budget-category-actual-expenses-#{category.id}")

      view
      |> element("#budget-category-#{category.id} [phx-click='edit']")
      |> render_click()

      food_form = form(view, "#budget-category-form-budget-category-form-#{category.id}")

      render_change(food_form, %{
        budget_category: %{
          estimation_mode: "total"
        }
      })

      assert has_element?(view, "label", "Estimated cost")

      view
      |> form("#budget-category-form-budget-category-form-#{category.id}", %{
        budget_category: %{
          estimation_mode: "total",
          estimated_expense: %{price: %{amount: "120.00", currency: "EUR"}}
        }
      })
      |> render_submit()

      category = Planning.get_food_budget_category!(trip)
      assert category.estimated_expense.price == Money.new(:EUR, "120.00")
      assert category.food_setting.calculation_mode == "total"
      refute category.recalculated
      assert has_element?(view, progress, "€0.00")
    end

    test "adds actual expenses continuously from the bottom of their category", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, category} =
        Planning.create_budget_category(trip, %{
          name: "Souvenirs",
          estimated_expense: %{price: Money.new(:EUR, "100.00")}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      sheet = element(view, "#budget-expense-sheet-#{category.id}")
      assert has_element?(sheet)

      render_hook(sheet, "expense_sheet_save", %{
        mode: "add",
        tail: nil,
        cells: [%{amount: "0", currency: "EUR"}]
      })

      assert Planning.get_budget_category!(category.id).actual_expenses == []

      render_hook(sheet, "expense_sheet_save", %{
        mode: "add",
        tail: nil,
        cells: [%{amount: "25.00", currency: "EUR"}]
      })

      assert [first] = Planning.get_budget_category!(category.id).actual_expenses

      render_hook(sheet, "expense_sheet_save", %{
        mode: "add",
        tail: to_string(first.id),
        cells: [%{amount: "15.00", currency: "EUR"}]
      })

      category = Planning.get_budget_category!(category.id)

      assert Enum.map(category.actual_expenses, & &1.price) ==
               [Money.new(:EUR, "25.00"), Money.new(:EUR, "15.00")]

      grid = "#budget-category-actual-expenses-#{category.id}"
      assert has_element?(view, grid, "€25.00")
      assert has_element?(view, grid, "€15.00")
    end

    test "manually reconciles a zero-actual category after the trip is finished", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: Trip.finished(), currency: "EUR"})

      {:ok, category} =
        Planning.create_budget_category(trip, %{
          name: "Souvenirs",
          estimated_expense: %{price: Money.new(:EUR, "100.00")}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      recalculate_button =
        "#budget-category-#{category.id} button[phx-click='recalculate']"

      assert has_element?(view, recalculate_button)

      view
      |> element(recalculate_button)
      |> render_click()

      category = Planning.get_budget_category!(category.id)
      assert category.estimated_expense.price == Money.new(:EUR, 0)
      assert_eventually_contains(view, "€0.00")
    end

    test "opens the full formatted note from a text preview", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      long_text = String.duplicate("Travel plans. ", 40)

      {:ok, note} =
        Planning.create_note(trip, %{
          title: "Trip report",
          text: "<p>Breakfast &amp; coffee</p><p>#{long_text}<strong>Bring tickets</strong></p>"
        })

      {:ok, other_note} = Planning.create_note(trip, %{title: "Other ideas"})
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes")

      assert has_element?(view, "#open-note-#{note.id}", "Breakfast & coffee Travel plans.")
      refute has_element?(view, "#open-note-#{note.id}", "Bring tickets")
      refute has_element?(view, "#read-note-#{note.id}")

      view
      |> element("#open-note-#{note.id}")
      |> render_click()

      assert has_element?(view, "#read-note-#{note.id} h2", "Trip report")
      assert has_element?(view, "#read-note-#{note.id} strong", "Bring tickets")
      refute has_element?(view, "#notes-#{trip.id} [role='dialog']")
      refute has_element?(view, "#note-new")
      refute has_element?(view, "#open-note-#{other_note.id}")
      note_path = assert_patch(view)
      assert URI.decode_query(URI.parse(note_path).query)["note"] == to_string(note.id)

      view
      |> element("#back-note-#{note.id}", "Back to notes")
      |> render_click()

      refute has_element?(view, "#read-note-#{note.id}")
      assert has_element?(view, "#open-note-#{note.id}")
      assert has_element?(view, "#open-note-#{other_note.id}")
      assert has_element?(view, "#note-new")

      render_patch(view, note_path)
      assert has_element?(view, "#read-note-#{note.id} strong", "Bring tickets")
    end

    test "opens a note directly, saves edits in the reader, and returns to the list on deletion",
         %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      {:ok, note} = Planning.create_note(trip, %{title: "Packing", text: "<p>Bring layers</p>"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes&note=#{note.id}")
      assert has_element?(view, "#read-note-#{note.id} h2", "Packing")

      view
      |> element("#note-#{note.id} button", "Edit")
      |> render_click()

      view
      |> form("#note-form-edit-note-#{note.id}", note: %{title: "Packing list"})
      |> render_submit(%{note: %{text: "<p>Remember the tickets</p>"}})

      assert has_element?(view, "#read-note-#{note.id} h2", "Packing list")
      assert has_element?(view, "#read-note-#{note.id}", "Remember the tickets")

      view
      |> element("#note-#{note.id} button[aria-label='Delete']")
      |> render_click()

      refute has_element?(view, "#read-note-#{note.id}")
      assert has_element?(view, "#notes-#{trip.id}", "No notes yet.")
      assert has_element?(view, "#note-new")
    end

    test "note URLs only open notes belonging to the current trip", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      other_note = note_fixture()

      for note_id <- [to_string(other_note.id), "invalid"] do
        {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes&note=#{note_id}")

        refute has_element?(view, "#read-note-#{other_note.id}")
        assert has_element?(view, "#notes-#{trip.id}", "No notes yet.")
      end
    end

    test "adds and edits a trip-wide note", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes")

      assert has_element?(view, "#notes-#{trip.id}", "No notes yet.")

      view
      |> element("#note-new button", "Add note")
      |> render_click()

      view
      |> form("#note-form-new-note-new", note: %{title: "Packing"})
      |> render_submit(%{note: %{text: "<p>Bring layers</p>"}})

      assert [note] = Planning.list_notes(trip)
      assert has_element?(view, "#open-note-#{note.id}", "Bring layers")

      view
      |> element("#note-#{note.id} button[aria-label='Edit']")
      |> render_click()

      view
      |> form("#note-form-edit-note-#{note.id}", note: %{title: "Packing list"})
      |> render_submit()

      assert has_element?(view, "#open-note-#{note.id}", "Packing list")
    end

    test "switching note editors uses separate editor elements and the selected note's content",
         %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      first_note =
        note_fixture(%{trip_id: trip.id, title: "Packing", text: "<p>Bring layers</p>"})

      second_note =
        note_fixture(%{trip_id: trip.id, title: "Food", text: "<p>Visit the market</p>"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes")

      view
      |> element("#note-#{first_note.id} button[aria-label='Edit']")
      |> render_click()

      [first_editor_id] =
        view
        |> render()
        |> Floki.parse_document!()
        |> Floki.find("[phx-hook='FormattedTextArea']")
        |> Floki.attribute("id")

      view
      |> form("#note-form-edit-note-#{first_note.id}")
      |> render_change(%{note: %{title: "Unsaved packing", text: "<p>Unsaved text</p>"}})

      view
      |> element("#note-#{second_note.id} button[aria-label='Edit']")
      |> render_click()

      refute has_element?(view, "#note-form-edit-note-#{first_note.id}")
      refute has_element?(view, "##{first_editor_id}")

      assert has_element?(
               view,
               "#note-form-edit-note-#{second_note.id} input[name='note[title]'][value='Food']"
             )

      [second_editor_id] =
        view
        |> render()
        |> Floki.parse_document!()
        |> Floki.find("[phx-hook='FormattedTextArea']")
        |> Floki.attribute("id")

      assert second_editor_id != first_editor_id

      assert view
             |> render()
             |> Floki.parse_document!()
             |> Floki.find("#note-form-edit-note-#{second_note.id} [data-editor-input]")
             |> Floki.attribute("value") == ["<p>Visit the market</p>"]

      assert Planning.get_note!(first_note.id).text == "<p>Bring layers</p>"
    end

    test "reorders trip notes via drag event", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      {:ok, note1} = Planning.create_note(trip, %{title: "First"})
      {:ok, note2} = Planning.create_note(trip, %{title: "Second"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes")

      render_hook(view, "reorder_note", %{
        "note_id" => Integer.to_string(note2.id),
        "position" => 0
      })

      # Assert
      [first | _] = Planning.list_notes(trip)
      assert first.id == note2.id
      assert note1.id != note2.id
    end

    test "keeps the notebook separate from day-by-day activities", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      {:ok, note} = Planning.create_note(trip, %{title: "Trip report"})

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")

      {:ok, _destination} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 0})

      {:ok, _view, html} = live(conn, ~p"/trips/#{trip.slug}?tab=notes")

      assert panel_text(html, "#trip-tab-panel-notes") =~ note.title
      refute panel_text(html, "#trip-tab-panel-notes") =~ berlin.name
      refute panel_text(html, "#trip-tab-panel-activities") =~ note.title
    end

    test "groups outside expenses in the budget and deletes outside activities separately", %{
      conn: conn
    } do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip =
        trip_fixture(%{
          author_id: user.id,
          status: "0_draft",
          dates_unknown: true,
          duration: 1
        })

      geonames_fixture()
      city = Geo.find_city_by_geonames_id("2950159")

      {:ok, inside_destination} =
        Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 0})

      {:ok, outside_destination} =
        Planning.create_destination(trip, %{city_id: city.id, start_day: 2, end_day: 2})

      {:ok, inside_activity} =
        Planning.create_activity(trip, %{
          name: "Inside activity",
          day_index: 0,
          priority: 2,
          expense: %{price: Money.new(:EUR, 1000), name: "Inside activity", trip_id: trip.id}
        })

      {:ok, outside_activity} =
        Planning.create_activity(trip, %{
          name: "Outside activity",
          day_index: 2,
          priority: 2,
          expense: %{price: Money.new(:EUR, 1000), name: "Outside activity", trip_id: trip.id}
        })

      {:ok, inside_day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Inside expense",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 1200), name: "Inside expense", trip_id: trip.id}
        })

      {:ok, outside_day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Outside expense",
          day_index: 2,
          expense: %{price: Money.new(:EUR, 1200), name: "Outside expense", trip_id: trip.id}
        })

      {:ok, note} = Planning.create_note(trip, %{title: "Trip report"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      outside_budget = "#budget-outside-trip-duration"

      assert has_element?(
               view,
               outside_budget,
               "Some items are scheduled outside of the trip duration"
             )

      assert has_element?(
               view,
               "#{outside_budget} [data-day-expense-id='#{outside_day_expense.id}']"
             )

      assert has_element?(
               view,
               "#{outside_budget} #budget-expense-activity-#{outside_activity.expense.id}"
             )

      refute has_element?(
               view,
               "#{outside_budget} [data-day-expense-id='#{inside_day_expense.id}']"
             )

      refute has_element?(view, "#{outside_budget} [id^='day-expense-new-']")

      view
      |> element("[phx-click='delete_outside_activities']")
      |> render_click()

      # Assert
      destinations = Planning.list_destinations(trip)
      refute Enum.any?(destinations, &(&1.id == outside_destination.id))
      assert Enum.any?(destinations, &(&1.id == inside_destination.id))

      activities = Planning.list_activities(trip)
      refute Enum.any?(activities, &(&1.id == outside_activity.id))
      assert Enum.any?(activities, &(&1.id == inside_activity.id))

      day_expenses = Planning.list_day_expenses(trip)
      assert Enum.any?(day_expenses, &(&1.id == outside_day_expense.id))
      assert Enum.any?(day_expenses, &(&1.id == inside_day_expense.id))

      assert [remaining_note] = Planning.list_notes(trip)
      assert remaining_note.id == note.id
    end

    test "renders trip page with accommodations", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create a trip with accommodations
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      accommodation =
        accommodation_fixture(%{
          trip_id: trip.id,
          name: "Grand Hotel Vienna",
          link: "https://example.com/hotel",
          location: %{address: "123 Main Street, Vienna"},
          note: "Great location near the city center",
          start_day: 0,
          end_day: 2,
          expense: %{
            price: Money.new(:EUR, 150),
            name: "Hotel booking",
            trip_id: trip.id
          }
        })

      # Act
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # Verify trip name is displayed
      assert html =~ trip.name

      # Verify accommodation details are rendered
      assert html =~ accommodation.name

      # 15000 cents = €150.00, 3 nights (end_day - start_day + 1 = 2 - 0 + 1 = 3), so €50.00 per night
      assert html =~ "€50.00"
      assert html =~ "night"
      assert html =~ "https://example.com/hotel"
      assert html =~ "123 Main Street, Vienna"
      assert html =~ "Great location near the city center"

      # Verify that the accommodation has edit and delete buttons
      assert has_element?(view, "[phx-click='edit']")
      assert has_element?(view, "[phx-click='delete']")

      # Verify that the itinerary tab is active and shows Hotel column
      assert has_element?(view, "button.pc-tab__underline--is-active", "Transfers and hotels")
      assert html =~ "Hotel"
    end

    test "edits only the clicked copy of a multi-day accommodation", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})

      accommodation =
        accommodation_fixture(%{
          trip_id: trip.id,
          name: "Three-night hotel",
          start_day: 0,
          end_day: 2
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("#trip-itinerary tbody tr:first-child td:nth-child(4) button[phx-click='edit']")
      |> render_click()

      assert has_element?(
               view,
               "form#accommodation-form-accommodation-#{accommodation.id}-day-0"
             )

      refute has_element?(
               view,
               "form#accommodation-form-accommodation-#{accommodation.id}-day-1"
             )

      assert view
             |> render()
             |> Floki.parse_document!()
             |> Floki.find("#trip-tab-panel-itinerary form[id^='accommodation-form-']")
             |> length() == 1
    end

    test "renders trip page with transfers", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)

      # Create a trip with transfers
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      transfer =
        transfer_fixture(%{
          trip_id: trip.id,
          transport_mode: "train",
          departure_time: "08:00",
          arrival_time: "12:00",
          note: "Fast train connection",
          vessel_number: "ICE 123",
          carrier: "Deutsche Bahn",
          departure_station: "Berlin Hauptbahnhof",
          arrival_station: "Hamburg Hauptbahnhof",
          day_index: 0,
          expense: %{
            price: Money.new(:EUR, 8900),
            name: "Train ticket",
            trip_id: trip.id
          }
        })

      # Act
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # Verify trip name is displayed
      assert html =~ trip.name

      # Verify transfer details are rendered
      assert html =~ transfer.vessel_number
      assert html =~ transfer.carrier
      assert html =~ "€8,900.00"
      assert html =~ "08:00"
      assert html =~ "12:00"
      assert html =~ "Fast train connection"

      # Verify that the transfer has edit and delete buttons
      assert has_element?(view, "[phx-click='edit']")
      assert has_element?(view, "[phx-click='delete']")

      # Verify that the itinerary tab is active
      assert has_element?(view, "button.pc-tab__underline--is-active", "Transfers and hotels")
    end

    test "opens day reorder modal from the transfers table", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      assert has_element?(view, "#open-reorder-days-0", "Move")

      view
      |> element("#open-reorder-days-0", "Move")
      |> render_click()

      assert has_element?(view, "#trip-reorder-days-modal")
      assert has_element?(view, "#save-day-order[disabled]", "Save")
      assert has_element?(view, "#cancel-day-order", "Cancel")
      assert has_element?(view, "#move-day-up-0")
      assert has_element?(view, "#move-day-down-0")

      for type <- ~w(destinations accommodations transfers activities day_expenses) do
        assert has_element?(view, "#day-move-type-#{type}[checked]")
      end
    end

    test "saves only the types selected for each staged move", %{conn: conn} do
      user = user_fixture()
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})
      transfer = transfer_fixture(%{trip_id: trip.id, day_index: 0})
      activity = activity_fixture(%{trip_id: trip.id, day_index: 1})
      expense = day_expense_fixture(%{trip_id: trip.id, day_index: 0})

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
      view |> element("#open-reorder-days-0") |> render_click()

      view
      |> form("#day-move-types-form", %{item_types: ["transfers"]})
      |> render_change()

      view |> element("#move-day-down-0") |> render_click()

      assert Planning.get_transfer!(transfer.id).day_index == 0
      assert Planning.get_activity!(activity.id).day_index == 1
      assert Planning.get_day_expense!(expense.id).day_index == 0
      assert has_element?(view, "#day-move-type-transfers[checked]")
      refute has_element?(view, "#day-move-type-activities[checked]")

      view
      |> form("#day-move-types-form", %{item_types: ["transfers", "activities"]})
      |> render_change()

      view |> element("#move-day-down-1") |> render_click()

      assert Planning.get_transfer!(transfer.id).day_index == 0
      view |> element("#save-day-order") |> render_click()

      assert Planning.get_transfer!(transfer.id).day_index == 2
      assert Planning.get_activity!(activity.id).day_index == 2
      assert Planning.get_day_expense!(expense.id).day_index == 0
    end

    test "disables moving days when all item types are unchecked", %{conn: conn} do
      user = user_fixture()
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})
      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
      view |> element("#open-reorder-days-0") |> render_click()
      view |> form("#day-move-types-form", %{item_types: [""]}) |> render_change()

      assert has_element?(
               view,
               "#day-move-types-form [role='status']",
               "Select at least one item type."
             )

      assert has_element?(view, "#move-day-down-0[disabled]")
      assert has_element?(view, "#move-day-up-1[disabled]")
    end

    test "translates the day reorder modal into Russian", %{conn: conn} do
      user = user_fixture(%{locale: "ru"})
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})
      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
      view |> element("#open-reorder-days-0") |> render_click()

      assert has_element?(view, "#trip-reorder-days-modal h3", "Изменить порядок дней")
      assert has_element?(view, "#day-move-types-form legend", "Что перемещать")
      assert has_element?(view, "#move-day-up-0[aria-label='Переместить день вверх']")
      assert has_element?(view, "#move-day-down-0[aria-label='Переместить день вниз']")

      for text <- ["Нет городов", "Нет трансферов", "Нет впечатлений", "Нет расходов"] do
        assert has_element?(view, "#trip-reorder-days-modal", text)
      end
    end

    test "reorders days from the modal and moves transfers", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})

      transfer_day0 =
        transfer_fixture(%{
          trip_id: trip.id,
          day_index: 0,
          vessel_number: "DAY0"
        })

      transfer_day1 =
        transfer_fixture(%{
          trip_id: trip.id,
          day_index: 1,
          vessel_number: "DAY1"
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("#open-reorder-days-0", "Move")
      |> render_click()

      view
      |> element("#move-day-down-0")
      |> render_click()

      assert Planning.get_transfer!(transfer_day0.id).day_index == 0
      assert Planning.get_transfer!(transfer_day1.id).day_index == 1

      view |> element("#save-day-order") |> render_click()

      refute has_element?(view, "#trip-reorder-days-modal")
      assert Planning.get_transfer!(transfer_day0.id).day_index == 1
      assert Planning.get_transfer!(transfer_day1.id).day_index == 0
    end

    test "previews city ranges, discards them on cancel, and saves only the intended days", %{
      conn: conn
    } do
      geonames_fixture()
      user = user_fixture()
      trip = trip_fixture(user, %{status: "0_draft"})
      berlin = Geo.find_city_by_geonames_id("2950159")
      hamburg = Geo.find_city_by_geonames_id("2911298")

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: hamburg.id, start_day: 2, end_day: 2})

      {:ok, view, _html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
      view |> element("#open-reorder-days-0") |> render_click()
      view |> element("#move-day-down-1") |> render_click()

      assert has_element?(view, "#reorder-day-0", "Berlin")
      assert has_element?(view, "#reorder-day-1", "Hamburg")
      refute has_element?(view, "#reorder-day-1", "Berlin")
      assert has_element?(view, "#reorder-day-2", "Berlin")
      refute has_element?(view, "#reorder-day-2", "Hamburg")

      view |> element("#cancel-day-order") |> render_click()
      refute has_element?(view, "#trip-reorder-days-modal")

      view |> element("#open-reorder-days-0") |> render_click()
      assert has_element?(view, "#reorder-day-1", "Berlin")
      assert has_element?(view, "#reorder-day-2", "Hamburg")
      assert has_element?(view, "#save-day-order[disabled]")

      view |> element("#move-day-down-1") |> render_click()
      view |> element("#save-day-order") |> render_click()

      destinations = Planning.list_destinations(trip)

      assert Enum.map(0..2, fn day ->
               day |> Planning.items_for_day(destinations) |> Enum.map(& &1.city_id)
             end) == [[berlin.id], [hamburg.id], [berlin.id]]
    end

    test "shows transfer form when clicking add transfer link", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      # Click the first "Add transfer" link in the first row
      view
      |> element("tr:first-child td a", "Add transfer")
      |> render_click()

      # Assert
      # Verify the transfer form appears with its components
      assert has_element?(view, "form[id^='transfer-form-']")
      assert has_element?(view, "label", "Transport")
      assert has_element?(view, "label", "Departure city")
      assert has_element?(view, "label", "Arrival city")
      assert has_element?(view, "label", "Departure time")
      assert has_element?(view, "label", "Arrival time")
      assert has_element?(view, "label", "Price")
      assert has_element?(view, "button", "Save")
      assert has_element?(view, "form[id^='transfer-form-'] button[phx-disable-with='Save']")
      assert has_element?(view, "button", "Cancel")
    end

    test "keeps one nested form open and clears it on cancel", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("tr:first-child td a", "Add transfer")
      |> render_click()

      assert has_element?(view, "form#transfer-form-new-transfer-new-0")

      view
      |> element("tr:first-child td a", "Add accommodation")
      |> render_click()

      refute has_element?(view, "form#transfer-form-new-transfer-new-0")
      assert has_element?(view, "form#accommodation-form-new-accommodation-new-0")

      view
      |> element("form#accommodation-form-new-accommodation-new-0 button", "Cancel")
      |> render_click()

      refute has_element?(view, "form#accommodation-form-new-accommodation-new-0")
    end

    test "rebuilds the complete transfer form on change and keeps validation failures open", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("tr:first-child td a", "Add transfer")
      |> render_click()

      form_selector = "form#transfer-form-new-transfer-new-0"

      view
      |> form(form_selector, %{
        transfer: %{
          transport_mode: "flight",
          departure_time: "08:15",
          arrival_time: "10:45",
          plus_one_day: "true",
          departure_station: "BER",
          arrival_station: "LHR",
          vessel_number: "HT 42",
          carrier: "Hamster Air",
          day_index: "0"
        }
      })
      |> render_change()

      assert has_element?(view, "#{form_selector} option[value='flight'][selected]")

      assert has_element?(
               view,
               "#{form_selector} input[name='transfer[departure_time]'][value='08:15']"
             )

      assert has_element?(
               view,
               "#{form_selector} input[name='transfer[arrival_time]'][value='10:45']"
             )

      assert has_element?(
               view,
               "#{form_selector} input[name='transfer[carrier]'][value='Hamster Air']"
             )

      assert has_element?(
               view,
               "#{form_selector} input[name='transfer[vessel_number]'][value='HT 42']"
             )

      view
      |> form(form_selector, %{transfer: %{transport_mode: "flight", day_index: "0"}})
      |> render_submit()

      assert has_element?(view, form_selector)
    end

    test "preserves transfer city selections when the form is replayed after reconnect", %{
      conn: conn
    } do
      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      hamburg = Geo.find_city_by_geonames_id("2911298")

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("tr:first-child td a", "Add transfer")
      |> render_click()

      form_selector = "form#transfer-form-new-transfer-new-0"
      departure_select = "#departure-city-input-new-transfer-new-0-live-select"
      arrival_select = "#arrival-city-input-new-transfer-new-0-live-select"

      # Native form recovery replays the form before LiveSelect restores its client-side selection.
      view
      |> element(form_selector)
      |> render_change(%{
        "_target" => ["transfer", "transport_mode"],
        "transfer" => %{
          "transport_mode" => "flight",
          "departure_city" => Jason.encode!(%{id: berlin.id, country: berlin.country.iso}),
          "departure_city_text_input" => Geo.city_text(berlin),
          "arrival_city" => Jason.encode!(%{id: hamburg.id, country: hamburg.country.iso}),
          "arrival_city_text_input" => Geo.city_text(hamburg),
          "departure_time" => "08:15",
          "arrival_time" => "10:45",
          "day_index" => "0"
        }
      })

      view
      |> element(departure_select)
      |> render_hook("selection_recovery", [
        %{
          "disabled" => false,
          "label" => Geo.city_text(berlin),
          "value" => %{"id" => berlin.id, "country" => berlin.country.iso}
        }
      ])

      view
      |> element(arrival_select)
      |> render_hook("selection_recovery", [
        %{
          "disabled" => false,
          "label" => Geo.city_text(hamburg),
          "value" => %{"id" => hamburg.id, "country" => hamburg.country.iso}
        }
      ])

      assert has_element?(
               view,
               "#{departure_select} input[name='transfer[departure_city]']:not([value=''])"
             )

      assert has_element?(
               view,
               "#{arrival_select} input[name='transfer[arrival_city]']:not([value=''])"
             )

      assert has_element?(
               view,
               "#{departure_select} input[name='transfer[departure_city_text_input]'][value*='#{berlin.name}']"
             )

      assert has_element?(
               view,
               "#{arrival_select} input[name='transfer[arrival_city_text_input]'][value*='#{hamburg.name}']"
             )
    end

    test "shows user's home city in transfer city default options", %{conn: conn} do
      geonames_fixture()
      home_city = Geo.find_city_by_geonames_id("2950159")
      home_city_name = home_city.name

      user = user_fixture(%{home_city_id: home_city.id})
      conn = log_in_user(conn, user)
      trip = trip_fixture(user, %{status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("tr:first-child td a", "Add transfer")
      |> render_click()

      view
      |> element("input[name='transfer[departure_city_text_input]']")
      |> render_click()

      assert render(view) =~ home_city_name
    end

    test "shows accommodation form when clicking add accommodation link", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      # Click the first "Add accommodation" link in the first row
      view
      |> element("tr:first-child td a", "Add accommodation")
      |> render_click()

      # Assert
      # Verify the accommodation form appears with its components
      assert has_element?(view, "form[id^='accommodation-form-']")
      assert has_element?(view, "label", "Name")
      assert has_element?(view, "label", "Date range")
      assert has_element?(view, "label", "Price")

      # Fill in the form fields
      view
      |> form("form[id^='accommodation-form-']", %{
        accommodation: %{
          name: "Test Hotel",
          expense: %{
            price: %{
              amount: "120.00",
              currency: "EUR"
            }
          }
        }
      })
      |> render_submit()

      # Verify that the accommodation was created in the database
      accommodations = Planning.list_accommodations(trip)
      assert length(accommodations) == 1

      accommodation = List.first(accommodations)
      assert accommodation.name == "Test Hotel"
      # 120.00 EUR
      assert accommodation.expense.price == Money.new(:EUR, "120.00")
    end

    test "keeps accommodation day selections renderable after form changes", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      view
      |> element("tr:first-child td a", "Add accommodation")
      |> render_click()

      form_selector = "form#accommodation-form-new-accommodation-new-0"

      view
      |> form(form_selector, %{
        accommodation: %{
          name: "Unsaved Hotel",
          start_day: "0",
          end_day: "2"
        }
      })
      |> render_change()

      assert has_element?(
               view,
               "#{form_selector} input[name='accommodation[name]'][value='Unsaved Hotel']"
             )

      assert has_element?(view, "#{form_selector} [id^='selected-range-display-']", "1")
    end

    test "renders accommodation with currency conversion and tooltip", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      # Create accommodation with USD price (different from user currency)
      accommodation =
        accommodation_fixture(%{
          trip_id: trip.id,
          name: "NYC Hotel",
          start_day: 0,
          end_day: 1,
          expense: %{
            # $100.00
            price: Money.new(:USD, 100),
            name: "Hotel booking",
            trip_id: trip.id
          }
        })

      # Act
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      # Assert
      # accommodation name is displayed
      assert html =~ accommodation.name

      # The money display element should have conversion styling (dotted underline and cursor-help)
      assert has_element?(view, "div.border-b.border-dotted.border-gray-400.cursor-help")

      # tooltip contains the original USD amount
      # It is now rendered in a hidden div that appears on hover
      assert has_element?(view, "div.hidden.group-hover\\:block", "$50.00")
    end

    test "uses current user default currency for trip budget display", %{conn: conn} do
      user = user_fixture(%{default_currency: "USD"})
      conn = log_in_user(conn, user)

      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, _expense} =
        Planning.create_expense(trip, %{price: Money.new(:EUR, 100), name: "Budget item"})

      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}")

      assert html =~ "$110.00"
      assert has_element?(view, "div.hidden.group-hover\\:block", "€100.00")
    end

    test "renders trip page with activities", %{conn: conn} do
      # Arrange
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      activity =
        activity_fixture(%{
          trip_id: trip.id,
          name: "Louvre Museum",
          description: "Book tickets before visiting the museum.",
          # Must see
          priority: 3,
          day_index: 0,
          expense: %{
            price: Money.new(:EUR, 2000),
            name: "Louvre Ticket",
            trip_id: trip.id
          }
        })

      # Act
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Assert

      assert html =~ "Louvre Museum"
      assert html =~ "€2,000.00"

      # Verify activity names stay prominent and priority is shown as an accent.
      assert has_element?(view, ".font-semibold", "Louvre Museum")
      assert has_element?(view, ".border-zinc-900", "Louvre Museum")
      assert has_element?(view, "[data-activity-drag-handle]", "1")
      assert has_element?(view, ".select-text", "Louvre Museum")

      assert has_element?(
               view,
               "[data-activity-toggle][data-offline-local][aria-label='Toggle activity details'][aria-expanded='false']"
             )

      assert has_element?(
               view,
               "#activity-content-#{activity.id}.hidden",
               "Book tickets before visiting the museum."
             )

      [toggle_commands] =
        html
        |> Floki.parse_document!()
        |> Floki.find("[data-activity-toggle]")
        |> Floki.attribute("phx-click")
        |> Enum.map(&Jason.decode!/1)

      assert Enum.map(toggle_commands, &hd/1) ==
               ["toggle", "toggle_class", "toggle_class", "toggle_attr"]

      assert has_element?(view, "#activity-chevron-right-#{activity.id}")
      assert has_element?(view, "#activity-chevron-down-#{activity.id}.hidden")

      # Verify edit/delete buttons
      assert has_element?(view, "[phx-click='edit']")
      assert has_element?(view, "[phx-click='delete']")
    end

    test "renders medium and low priority activities distinctly", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      _medium_priority_activity =
        activity_fixture(%{
          trip_id: trip.id,
          name: "Medium priority activity",
          priority: 2,
          day_index: 0
        })

      _low_priority_activity =
        activity_fixture(%{
          trip_id: trip.id,
          name: "Low priority activity",
          priority: 1,
          day_index: 0
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      assert has_element?(view, ".border-zinc-400", "Medium priority activity")
      assert has_element?(view, ".border-zinc-200", "Low priority activity")
    end

    test "shows activity form when clicking add activity button", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Museum"})
      activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Park"})

      # Act
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Click the add activity button for day 0

      view
      |> element("#activity-new-0 [phx-click='add_activity']")
      |> render_click()

      # Assert

      assert has_element?(view, "form[id*='activity-form-new-activity-new-0']")
      assert has_element?(view, "p", "Add new activity")
      assert has_element?(view, "span", "3")
      assert has_element?(view, "label", "Activity Name")
      assert has_element?(view, "label", "Priority")
      assert has_element?(view, "label", "Price")

      assert has_element?(
               view,
               "form[id*='activity-form-new-activity-new-0'] button[phx-disable-with='Save']"
             )

      assert has_element?(
               view,
               "form[id*='activity-form-new-activity-new-0'] input[name='activity[expense][price][amount]'][value='']"
             )
    end

    test "shows activity position when editing an activity", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Museum"})

      second_activity =
        activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Park"})

      # Act

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      view
      |> element("[data-activity-id='#{second_activity.id}'] [phx-click='edit']")
      |> render_click()

      # Assert

      assert has_element?(view, "p", "Park")
      assert has_element?(view, "span", "2")
    end

    test "keeps the default activity priority selected after form changes", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      view
      |> element("#activity-new-0 [phx-click='add_activity']")
      |> render_click()

      form_selector = "form[id*='activity-form-new-activity-new-0']"

      assert has_element?(
               view,
               "#{form_selector} input[name='activity[priority]'][value='2'][checked]"
             )

      view
      |> form(form_selector, %{activity: %{name: "Museum"}})
      |> render_change()

      assert has_element?(
               view,
               "#{form_selector} input[name='activity[priority]'][value='2'][checked]"
             )
    end

    test "shows activity priority validation errors", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      view
      |> element("#activity-new-0 [phx-click='add_activity']")
      |> render_click()

      form_selector = "form[id*='activity-form-new-activity-new-0']"

      view
      |> element(form_selector)
      |> render_submit(%{
        "activity" => %{
          "name" => "Museum",
          "priority" => "4",
          "day_index" => "0",
          "expense" => %{"price" => %{"amount" => "0", "currency" => "EUR"}}
        }
      })

      assert has_element?(view, "#{form_selector} .pc-form-field-error", "is invalid")

      assert has_element?(
               view,
               "#{form_selector} input[name='activity[expense][price][amount]'][value='']"
             )

      assert Planning.list_activities(trip) == []
    end

    test "creates an activity with zero cost when the cost is left blank", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()

      activity_form =
        form(view, "form[id*='activity-form-new-activity-new-0']", %{
          activity: %{name: "Free museum", expense: %{price: %{amount: "", currency: "EUR"}}}
        })

      render_change(activity_form)
      render_submit(activity_form)

      assert [activity] = Planning.list_activities(trip)
      assert activity.name == "Free museum"
      assert activity.expense.price == Money.new(:EUR, 0)
      refute has_element?(view, "form[id*='activity-form-new-activity-new-0']")
    end

    test "saves zero in the selected currency when clearing an activity cost", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      activity =
        activity_fixture(%{
          trip_id: trip.id,
          day_index: 0,
          expense: %{price: Money.new(:EUR, 25), trip_id: trip.id}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
      view |> element("[data-activity-id='#{activity.id}'] [phx-click='edit']") |> render_click()

      activity_form =
        form(view, "#activity-form-activity-form-#{activity.id}", %{
          activity: %{expense: %{price: %{amount: "", currency: "USD"}}}
        })

      render_change(activity_form)
      render_submit(activity_form)

      assert Planning.get_activity!(activity.id).expense.price == Money.new(:USD, 0)
      refute has_element?(view, "#activity-form-activity-form-#{activity.id}")
    end

    test "can create activity via form", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Act

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Open form

      view
      |> element("#activity-new-0 [phx-click='add_activity']")
      |> render_click()

      # Submit form

      view
      |> form("form[id*='activity-form-new-activity-new-0']", %{
        activity: %{
          name: "Eiffel Tower",
          priority: "3",
          day_index: "0",
          expense: %{
            price: %{
              amount: "25.00",
              currency: "EUR"
            }
          }
        }
      })
      |> render_submit()

      # Assert

      assert has_element?(view, "div", "Eiffel Tower")
      assert has_element?(view, ".font-semibold", "Eiffel Tower")
      assert has_element?(view, ".border-zinc-900", "Eiffel Tower")

      # Verify DB
      activities = Planning.list_activities(trip)
      assert length(activities) == 1

      activity = List.first(activities)
      assert activity.name == "Eiffel Tower"
      assert activity.priority == 3
    end

    test "can move and delete a newly created activity without reloading", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 2})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      view
      |> element("#activity-new-0 [phx-click='add_activity']")
      |> render_click()

      view
      |> form("form[id*='activity-form-new-activity-new-0']", %{
        activity: %{
          name: "New activity",
          priority: "2",
          day_index: "0",
          expense: %{price: %{amount: "0", currency: "EUR"}}
        }
      })
      |> render_submit()

      [activity] = Planning.list_activities(trip)

      assert has_element?(
               view,
               "[data-activity-drop-zone][data-target-day='0'] [data-activity-id='#{activity.id}']"
             )

      render_hook(view, "move_activity", %{
        "activity_id" => to_string(activity.id),
        "new_day_index" => 1,
        "position" => 0
      })

      assert Planning.get_activity!(activity.id).day_index == 1

      refute has_element?(
               view,
               "[data-activity-drop-zone][data-target-day='0'] [data-activity-id='#{activity.id}']"
             )

      assert has_element?(
               view,
               "[data-activity-drop-zone][data-target-day='1'] [data-activity-id='#{activity.id}']"
             )

      view
      |> element("[data-activity-id='#{activity.id}'] [phx-click='delete']")
      |> render_click()

      refute Enum.any?(Planning.list_activities(trip), &(&1.id == activity.id))
      refute has_element?(view, "[data-activity-id='#{activity.id}']")
    end

    test "updates hidden budget day rows when an activity expense becomes nonzero or zero", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      activity =
        activity_fixture(%{
          trip_id: trip.id,
          day_index: 0,
          name: "Museum",
          expense: %{price: Money.new(:EUR, 0), name: "Museum", trip_id: trip.id}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
      row = "#budget-expense-activity-#{activity.expense.id}"
      refute has_element?(view, row)

      {:ok, updated_activity} =
        Planning.update_activity(activity, %{
          expense: %{id: activity.expense.id, price: Money.new(:EUR, 25)}
        })

      assert_eventually_contains(view, "€25.00")
      assert has_element?(view, row)
      refute panel_text(render(view), "#trip-tab-panel-budget") =~ "Day expenses"

      {:ok, _activity} =
        Planning.update_activity(updated_activity, %{
          expense: %{id: activity.expense.id, price: Money.new(:EUR, 0)}
        })

      assert_eventually_contains(view, "€0.00")
      refute has_element?(view, row)
    end

    test "shows day expense form when clicking add expense button", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, _activity} =
        Planning.create_activity(trip, %{
          name: "Anchor activity",
          day_index: 0,
          priority: 2,
          expense: %{price: Money.new(:EUR, 1), name: "Anchor activity", trip_id: trip.id}
        })

      # Act

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      # Click the add expense button for day 0
      view
      |> element("#day-expense-new-0 [phx-click='add_day_expense']")
      |> render_click()

      # Assert

      assert has_element?(view, "form[id*='day-expense-form-new-day-expense-new-0']")
      assert has_element?(view, "label", "Name")
      assert has_element?(view, "label", "Price")
      assert has_element?(view, "label", "Link")
    end

    test "can create the first expense for a day from the budget tab", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)

      trip =
        trip_fixture(%{author_id: user.id, status: "0_draft", dates_unknown: true, duration: 3})

      # Act

      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")
      refute panel_text(html, "#trip-tab-panel-budget") =~ "Day expenses"
      assert has_element?(view, "#budget-#{trip.id} .text-xl.font-semibold.py-2", "Day 3")

      # Open form
      view
      |> element("#day-expense-new-2 a", "Add expense")
      |> render_click()

      assert has_element?(
               view,
               "#day-expense-new-2 input[name='day_expense[day_index]'][value='2']"
             )

      # Submit form
      view
      |> form("form[id*='day-expense-form-new-day-expense-new-2']", %{
        day_expense: %{
          name: "Metro card",
          link: "https://example.com/metro-card",
          expense: %{
            price: %{
              amount: "12.00",
              currency: "EUR"
            }
          }
        }
      })
      |> render_submit()

      # Assert

      assert has_element?(view, "div", "Metro card")

      # Verify DB
      day_expenses = Planning.list_day_expenses(trip)
      assert length(day_expenses) == 1

      day_expense = List.first(day_expenses)
      assert day_expense.name == "Metro card"
      assert day_expense.link == "https://example.com/metro-card"
      assert day_expense.day_index == 2

      assert panel_text(render(view), "#trip-tab-panel-budget") =~ "Day expenses"
      assert has_element?(view, "a[href='https://example.com/metro-card'][target='_blank']")
    end

    test "can delete day expense from budget tab", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      {:ok, day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Metro card",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 12), name: "Metro card", trip_id: trip.id}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      view
      |> element("[data-day-expense-id='#{day_expense.id}'] [phx-click='delete']")
      |> render_click()

      day_expenses = Planning.list_day_expenses(trip)
      refute Enum.any?(day_expenses, &(&1.id == day_expense.id))
    end

    test "recalculates budget when the food category changes", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})
      food_category = Planning.get_food_budget_category!(trip)

      {:ok, _expense} =
        Planning.create_expense(trip, %{price: Money.new(:EUR, 40), name: "Souvenirs"})

      trip = Planning.get_trip!(trip.id)

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      assert render(view) =~ "€40.00"

      {:ok, updated_food_category} =
        Planning.update_budget_category(food_category, %{
          food_setting: %{
            price_per_day: Money.new(:EUR, 10),
            days_count: 2,
            people_count: 3,
            calculation_mode: "per_day"
          }
        })

      assert updated_food_category.estimated_expense.price == Money.new(:EUR, 60)

      assert has_element?(view, "#budget-category-#{food_category.id}", "Food")
      assert_eventually_contains(view, "€100.00")
    end

    test "recalculates budget for standalone expense create/update/delete events", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}")

      assert render(view) =~ "€0.00"

      {:ok, created_expense} =
        Planning.create_expense(trip, %{price: Money.new(:EUR, 40), name: "Souvenirs"})

      assert created_expense.price == Money.new(:EUR, 40)
      assert_eventually_contains(view, "€40.00")

      {:ok, updated_expense} =
        Planning.update_expense(created_expense, %{price: Money.new(:EUR, 90)})

      assert updated_expense.price == Money.new(:EUR, 90)
      assert_eventually_contains(view, "€90.00")

      {:ok, deleted_expense} = Planning.delete_expense(updated_expense)

      assert deleted_expense.id == updated_expense.id
      assert_eventually_contains(view, "€0.00")
    end

    test "recalculates budget for all expense-bearing entities", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", currency: "EUR"})

      {:ok, _base_expense} =
        Planning.create_expense(trip, %{price: Money.new(:EUR, 10), name: "Base"})

      {:ok, accommodation} =
        Planning.create_accommodation(trip, %{
          name: "Hotel",
          start_day: 0,
          end_day: 0,
          expense: %{price: Money.new(:EUR, 20), name: "Hotel", trip_id: trip.id}
        })

      geonames_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")
      hamburg = Geo.find_city_by_geonames_id("2911298")

      {:ok, transfer} =
        Planning.create_transfer(trip, %{
          transport_mode: "train",
          departure_city_id: berlin.id,
          arrival_city_id: hamburg.id,
          departure_time: "08:00",
          arrival_time: "12:00",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 30), name: "Train", trip_id: trip.id}
        })

      {:ok, activity} =
        Planning.create_activity(trip, %{
          name: "Museum",
          day_index: 0,
          priority: 2,
          expense: %{price: Money.new(:EUR, 40), name: "Museum", trip_id: trip.id}
        })

      {:ok, day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Snacks",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 50), name: "Snacks", trip_id: trip.id}
        })

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=budget")

      assert render(view) =~ "€150.00"

      {:ok, updated_accommodation} =
        Planning.update_accommodation(accommodation, %{
          expense: %{id: accommodation.expense.id, price: Money.new(:EUR, 25)}
        })

      assert updated_accommodation.expense.price == Money.new(:EUR, 25)
      assert_eventually_contains(view, "€155.00")

      {:ok, updated_transfer} =
        Planning.update_transfer(transfer, %{
          expense: %{id: transfer.expense.id, price: Money.new(:EUR, 35)}
        })

      assert updated_transfer.expense.price == Money.new(:EUR, 35)
      assert_eventually_contains(view, "€160.00")

      {:ok, updated_activity} =
        Planning.update_activity(activity, %{
          expense: %{id: activity.expense.id, price: Money.new(:EUR, 45)}
        })

      assert updated_activity.expense.price == Money.new(:EUR, 45)
      assert_eventually_contains(view, "€165.00")

      {:ok, updated_day_expense} =
        Planning.update_day_expense(day_expense, %{
          expense: %{id: day_expense.expense.id, price: Money.new(:EUR, 55)}
        })

      assert updated_day_expense.expense.price == Money.new(:EUR, 55)
      assert_eventually_contains(view, "€170.00")

      {:ok, deleted_day_expense} = Planning.delete_day_expense(updated_day_expense)

      assert deleted_day_expense.id == updated_day_expense.id
      assert_eventually_contains(view, "€115.00")

      {:ok, created_day_expense} =
        Planning.create_day_expense(trip, %{
          name: "Coffee",
          day_index: 0,
          expense: %{price: Money.new(:EUR, 20), name: "Coffee", trip_id: trip.id}
        })

      assert created_day_expense.expense.price == Money.new(:EUR, 20)
      assert_eventually_contains(view, "€135.00")
    end

    test "can move an activity to the last day using the scrollable picker", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      trip =
        trip_fixture(%{author_id: user.id, status: "0_draft", dates_unknown: true, duration: 30})

      activity = activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Museum"})
      existing = activity_fixture(%{trip_id: trip.id, day_index: 29, name: "Park"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      assert has_element?(view, "#move-activity-#{activity.id}[aria-haspopup='dialog']")
      picker = "#move-activity-modal-#{activity.id}"
      refute has_element?(view, picker)

      view |> element("#move-activity-#{activity.id}") |> render_click()

      assert has_element?(view, "#{picker}[phx-mounted]")
      assert has_element?(view, "#{picker} [data-activity-day-picker].max-h-60.overflow-y-auto")
      assert has_element?(view, "#{picker} button[data-day-index='0'][disabled]", "Day 1")
      assert has_element?(view, "#{picker} button[data-day-index='29']", "Day 30")
      refute has_element?(view, "#{picker} button[data-day-index='30']")

      view |> element("#{picker} button[data-day-index='29']") |> render_click()

      assert Planning.get_activity!(activity.id).day_index == 29

      assert Enum.map(Planning.activities_for_day(29, Planning.list_activities(trip)), & &1.id) ==
               [existing.id, activity.id]

      assert has_element?(view, "[data-target-day='29'] [data-activity-id='#{activity.id}']")
      refute has_element?(view, picker)

      view |> element("#move-activity-#{activity.id}") |> render_click()
      assert has_element?(view, "#{picker} button[data-day-index='29'][disabled]")

      view |> element("#{picker} button", "Close") |> render_click()
      refute has_element?(view, picker)

      view |> element("#move-activity-#{activity.id}") |> render_click()
      assert has_element?(view, picker)
    end

    test "shows dates in the activity move picker", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})
      activity = activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Museum"})

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      assert has_element?(view, "#move-activity-#{activity.id}[aria-haspopup='dialog']")
      refute has_element?(view, "#move-activity-modal-#{activity.id}")

      view |> element("#move-activity-#{activity.id}") |> render_click()

      assert has_element?(
               view,
               "#move-activity-modal-#{activity.id} button[data-day-index='1']",
               HamsterTravelWeb.Cldr.date_with_weekday(Date.add(trip.start_date, 1))
             )
    end

    test "can move activity via drag and drop", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft", duration: 3})

      activity =
        activity_fixture(%{
          trip_id: trip.id,
          day_index: 0,
          name: "Morning Walk"
        })

      # Act

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Simulate drag and drop via hook event
      assert has_element?(view, "#activities-#{trip.id}[data-can-edit='true']")
      assert has_element?(view, ".draggable-activity")

      render_hook(view, "move_activity", %{
        "activity_id" => to_string(activity.id),
        "new_day_index" => 1,
        "position" => 0
      })

      # Assert

      updated_activity = Planning.get_activity!(activity.id)
      assert updated_activity.day_index == 1
    end

    test "can reorder activity within day", %{conn: conn} do
      # Arrange

      user = user_fixture()
      conn = log_in_user(conn, user)
      trip = trip_fixture(%{author_id: user.id, status: "0_draft"})

      # Create two activities on same day
      a1 = activity_fixture(%{trip_id: trip.id, day_index: 0, name: "First"})
      a2 = activity_fixture(%{trip_id: trip.id, day_index: 0, name: "Second"})

      # Act

      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")

      # Move "First" (a1) to position 1 (after "Second")
      render_hook(view, "reorder_activity", %{
        "activity_id" => to_string(a1.id),
        "position" => 1
      })

      # Assert

      rendered_order =
        view
        |> render()
        |> Floki.parse_document!()
        |> Floki.find("[data-activity-drop-zone][data-target-day='0'] [data-activity-id]")
        |> Floki.attribute("data-activity-id")

      assert rendered_order == [to_string(a2.id), to_string(a1.id)]

      activities = Planning.activities_for_day(0, Planning.list_activities(trip))

      [first, second] = activities
      assert first.id == a2.id
      assert second.id == a1.id
    end
  end

  defp assert_eventually_contains(view, expected_text, attempts_left \\ 20)

  defp assert_eventually_contains(view, expected_text, attempts_left) when attempts_left > 0 do
    html = render(view)

    if html =~ expected_text do
      assert html =~ expected_text
    else
      Process.sleep(20)
      assert_eventually_contains(view, expected_text, attempts_left - 1)
    end
  end

  defp assert_eventually_contains(_view, expected_text, 0) do
    flunk("expected rendered LiveView to include #{inspect(expected_text)}")
  end

  defp panel_text(html, selector) do
    html
    |> Floki.parse_document!()
    |> Floki.find(selector)
    |> Floki.text(sep: " ")
  end

  defp with_pdf_renderer(renderer, fun) do
    original = Application.get_env(:hamster_travel, :trip_pdf_renderer)
    Application.put_env(:hamster_travel, :trip_pdf_renderer, renderer)

    try do
      fun.()
    after
      Application.put_env(:hamster_travel, :trip_pdf_renderer, original)
    end
  end
end
