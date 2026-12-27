defmodule HamsterTravelWeb.Planning.McpTripTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp
  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning

  test "an MCP activity without a cost keeps an existing trip readable", %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{})

    {:ok, result} =
      Mcp.call(user, ~w(travel:read travel:write), "update_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip_id" => trip.id,
        "expected_revision" => Records.revision(Planning.get_trip!(trip.id)),
        "items" => [
          %{"type" => "activity", "data" => %{"name" => "Pokémon Café Tokyo", "day_index" => 0}}
        ]
      })

    activity = Planning.get_activity!(hd(result.results).id)
    assert activity.expense == nil

    {:ok, view, html} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
    assert html =~ "Pokémon Café Tokyo"
    assert render(view) =~ "Pokémon Café Tokyo"
  end

  test "a whole MCP trip without costs renders every tab and exports to PDF", %{conn: conn} do
    user = user_fixture()
    geonames_fixture()
    city = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

    {:ok, result} =
      Mcp.call(user, ~w(travel:read travel:write), "create_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip" => %{"name" => "Unpriced trip", "duration" => 3},
        "items" => [
          %{
            "type" => "accommodation",
            "data" => %{"name" => "Hotel", "start_day" => 0, "end_day" => 1}
          },
          %{
            "type" => "transfer",
            "data" => %{
              "transport_mode" => "train",
              "day_index" => 0,
              "departure_city_id" => city.id,
              "arrival_city_id" => city.id,
              "departure_time" => "09:00",
              "arrival_time" => "10:00"
            }
          },
          %{"type" => "activity", "data" => %{"name" => "Museum", "day_index" => 0}},
          %{"type" => "day_expense", "data" => %{"name" => "Lunch", "day_index" => 0}}
        ]
      })

    trip = Planning.get_trip!(result.trip_id)
    conn = log_in_user(conn, user)

    for tab <- ~w(itinerary activities budget notes) do
      {:ok, view, html} = live(conn, ~p"/trips/#{trip.slug}?tab=#{tab}")
      assert html =~ "Unpriced trip"
      assert render(view) =~ "Unpriced trip"
    end

    assert HamsterTravelWeb.TripPdf.to_html(trip, "EUR") =~ "Museum"
    assert hd(Planning.get_trip!(trip.id).activities).expense == nil

    for {type, section, form_prefix} <- [
          {"accommodation", :accommodations, "accommodation-form-"},
          {"transfer", :transfers, "transfer-form-"},
          {"activity", :activities, "activity-form-"},
          {"day_expense", :day_expenses, "day-expense-form-"}
        ] do
      item = trip |> Map.fetch!(section) |> hd()
      tab = item_tab(type)
      {:ok, view, _html} = live(conn, ~p"/trips/#{trip.slug}?tab=#{tab}")
      open_item_form(view, type, item.id)

      selector = "form[id^='#{form_prefix}']"
      params = %{type => %{"expense" => %{"price" => %{"amount" => "", "currency" => "EUR"}}}}
      view |> form(selector, params) |> render_change()
      view |> form(selector, params) |> render_submit()
      refute has_element?(view, selector)

      assert trip.id
             |> Planning.get_trip!()
             |> Map.fetch!(section)
             |> hd()
             |> Map.fetch!(:expense) == nil

      open_item_form(view, type, item.id)
      params = put_in(params, [type, "expense", "price", "amount"], "25")
      view |> form(selector, params) |> render_change()
      view |> form(selector, params) |> render_submit()
      refute has_element?(view, selector)

      expense =
        trip.id |> Planning.get_trip!() |> Map.fetch!(section) |> hd() |> Map.fetch!(:expense)

      assert expense.price == Money.new(:EUR, 25)
      assert expense.trip_id == trip.id
    end
  end

  test "MCP bookmarks appear on an open map and remain editable as plain text", %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{}) |> then(&Planning.get_trip!(&1.id))

    {:ok, view, _} =
      live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities&view=map")

    description = "Hours: 09:00–18:00\nA < B & C. Visit the garden."

    {:ok, result} =
      Mcp.call(user, ~w(travel:read travel:write), "update_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip_id" => trip.id,
        "expected_revision" => Records.revision(trip),
        "items" => [
          %{
            "type" => "bookmarked_place",
            "data" => %{
              "name" => "Museum garden",
              "description" => description,
              "location" => %{"address" => "Garden street", "lat" => 48.86, "lon" => 2.33}
            }
          }
        ]
      })

    [saved] = result.results
    render(view)
    view |> element("[phx-click=map_bookmarks_toggle]") |> render_click()
    assert has_element?(view, "[data-bookmark-item='#{saved.id}']", "Museum garden")
    refute has_element?(view, "[data-map-activity]")

    view
    |> element("[data-bookmark-item='#{saved.id}'] [phx-click=map_edit_bookmark]")
    |> render_click()

    textarea = view |> element("#bookmarked-place-form textarea") |> render()
    assert textarea =~ description |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

    view
    |> form("#bookmarked-place-form", %{"bookmarked_place" => %{"name" => "Museum garden edited"}})
    |> render_submit()

    assert hd(Planning.list_bookmarked_places(trip)).description == description
    assert hd(Planning.list_bookmarked_places(trip)).location.lat == 48.86
    refute has_element?(view, "#bookmarked-place-form")
  end

  defp item_tab("activity"), do: "activities"
  defp item_tab("day_expense"), do: "budget"
  defp item_tab(_type), do: "itinerary"

  defp open_item_form(view, "accommodation", id) do
    send(view.pid, {:open_form, "edit", "accommodation", id, "accommodation-#{id}-day-0"})
    render(view)
  end

  defp open_item_form(view, type, id) do
    send(view.pid, {:open_form, "edit", String.replace(type, "_", "-"), id})
    render(view)
  end
end
