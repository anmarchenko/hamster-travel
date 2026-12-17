defmodule HamsterTravelWeb.Planning.AccommodationPlacesTest do
  use HamsterTravelWeb.ConnCase
  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  alias HamsterTravel.Places.{PlaceDetails, PlaceSuggestion}
  alias HamsterTravel.Planning

  defmodule Provider do
    @behaviour HamsterTravel.Places.PlaceSearch
    def available?, do: true

    def suggest_places(query, options) do
      if owner = Application.get_env(:hamster_travel, :places)[:observer],
        do: send(owner, {:hotel_query, query, options})

      if query == "error", do: {:error, :provider_error}, else: {:ok, [hotel()]}
    end

    def search_places(query, options), do: suggest_places(query, options)
    def suggest_addresses(query, options), do: suggest_places(query, options)

    def place_details(_, options) do
      if owner = Application.get_env(:hamster_travel, :places)[:observer],
        do: send(owner, {:hotel_details, options})

      case Application.get_env(:hamster_travel, :places)[:details_result] do
        {:delay, owner} ->
          send(owner, {:hotel_details_task, self()})

          receive do
            {:complete, result} -> result
          end

        _ ->
          {:ok, %PlaceDetails{website: "https://hotel.example.com/", opening_hours: "24/7"}}
      end
    end

    defp hotel do
      %PlaceSuggestion{
        name: "Hilton Tokyo",
        address: "6-6-2 Nishi-Shinjuku, Tokyo",
        lat: 35.692,
        lon: 139.691,
        kind: "amenity",
        category: "accommodation.hotel",
        provider_id: "hotel-1"
      }
    end
  end

  setup %{conn: conn} do
    previous = Application.get_env(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.merge(previous, provider: Provider, observer: self())
    )

    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    user = user_fixture()
    trip = trip_fixture(user, %{})
    conn = log_in_user(conn, user)
    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}")
    view |> element("tr:first-child td a", "Add accommodation") |> render_click()
    %{view: view, trip: trip, conn: conn}
  end

  defp form_selector, do: "form[id^=accommodation-form-]"
  defp input_selector(mode), do: "[phx-hook=LocationInput][id^=accommodation-#{mode}-location-]"

  defp params(name \\ "Hilton") do
    %{
      "name" => name,
      "location" => %{"address" => ""},
      "link" => "",
      "note" => "<p>Late arrival</p>",
      "start_day" => "0",
      "end_day" => "1",
      "expense" => %{"price" => %{"amount" => "125", "currency" => "EUR"}}
    }
  end

  defp suggest(view, mode \\ "name") do
    view
    |> element(input_selector(mode))
    |> render_hook("suggest", %{query: "Hilton", revision: 1})

    render_async(view)
  end

  defp select(view, mode, params) do
    key =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#{input_selector(mode)} [data-location-option]")
      |> Floki.attribute("data-location-key")
      |> hd()

    view
    |> element(input_selector(mode))
    |> render_hook("select_location", %{
      key: key,
      query: "Hilton",
      revision: 1,
      form: Plug.Conn.Query.encode(%{"accommodation" => params})
    })

    render_async(view)
  end

  test "name search fills a hotel location and empty website while preserving the draft", %{
    view: view,
    trip: trip
  } do
    suggest(view)
    assert_receive {:hotel_query, "Hilton", options}
    assert options[:purpose] == :accommodation
    select(view, "name", params())
    assert_receive {:hotel_details, options}
    assert options[:language] == "en"

    assert has_element?(
             view,
             "input[name='accommodation[link]'][value='https://hotel.example.com/']"
           )

    saved =
      params("Family room")
      |> put_in(["location", "address"], "6-6-2 Nishi-Shinjuku, Tokyo")
      |> Map.put("link", "https://hotel.example.com/")

    view |> form(form_selector()) |> render_submit(accommodation: saved)
    assert [hotel] = Planning.list_accommodations(trip)
    assert hotel.name == "Family room"
    assert hotel.location.lat == 35.692
    assert hotel.location.location_provider_id == "hotel-1"
    assert hotel.note =~ "Late arrival"
    assert hotel.end_day == 1
    assert hotel.expense.price == Money.new(:EUR, "125")
  end

  test "address lookup preserves a custom name and booking link", %{view: view, trip: trip} do
    suggest(view, "address")

    draft =
      params("Family apartment") |> Map.put("link", "https://booking.example.com/reservation")

    select(view, "address", draft)
    saved = put_in(draft, ["location", "address"], "6-6-2 Nishi-Shinjuku, Tokyo")
    view |> form(form_selector()) |> render_submit(accommodation: saved)
    assert [hotel] = Planning.list_accommodations(trip)
    assert hotel.name == "Family apartment"
    assert hotel.location.location_source == :geoapify_address
    assert hotel.link == draft["link"]
    refute_receive {:hotel_details, _}
  end

  test "free-text hotels save through a search failure and unselected coordinates are ignored",
       %{view: view, trip: trip} do
    view
    |> element(input_selector("name"))
    |> render_hook("suggest", %{query: "error", revision: 1})

    render_async(view)
    assert has_element?(view, "[role=status]", "Search is unavailable")

    draft =
      Map.merge(params("Hotel TBD"), %{
        "location" => %{"lat" => "40", "lon" => "50", "location_source" => "geoapify_place"}
      })

    view |> form(form_selector()) |> render_submit(accommodation: draft)
    assert [%{name: "Hotel TBD", location: nil}] = Planning.list_accommodations(trip)
  end

  test "hotel entry has no manual coordinate controls", %{view: view} do
    refute has_element?(view, "input[name='accommodation[manual_location]']")
    refute has_element?(view, "input[name='accommodation[location][lat]']")
    refute has_element?(view, "input[name='accommodation[location][lon]']")
  end

  test "async website lookup preserves a custom link typed while waiting", %{view: view} do
    config = Application.get_env(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.put(config, :details_result, {:delay, self()})
    )

    suggest(view)

    key =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#{input_selector("name")} [data-location-option]")
      |> Floki.attribute("data-location-key")
      |> hd()

    view
    |> element(input_selector("name"))
    |> render_hook("select_location", %{
      key: key,
      query: "Hilton",
      revision: 1,
      form: Plug.Conn.Query.encode(%{"accommodation" => params()})
    })

    assert_receive {:hotel_details_task, task}

    draft =
      params("Hilton Tokyo")
      |> put_in(["location", "address"], "6-6-2 Nishi-Shinjuku, Tokyo")
      |> Map.put("link", "https://my-booking.example.com/")

    view |> form(form_selector()) |> render_change(accommodation: draft)
    send(task, {:complete, {:ok, %PlaceDetails{website: "https://hotel.example.com/"}}})
    render_async(view)

    assert has_element?(
             view,
             "input[name='accommodation[link]'][value='https://my-booking.example.com/']"
           )
  end

  test "parent refresh preserves an unsaved hotel draft", %{view: view, trip: trip} do
    view |> form(form_selector()) |> render_change(accommodation: params("Draft hotel"))
    Planning.notify_trip_updated(Planning.get_trip!(trip.id))
    render(view)
    assert has_element?(view, "input[name='accommodation[name]'][value='Draft hotel']")
  end
end
