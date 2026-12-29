defmodule HamsterTravelWeb.Planning.TransferPlacesTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravel.Places.PlaceSuggestion

  defmodule Provider do
    @behaviour HamsterTravel.Places.PlaceSearch
    def available?, do: true
    def place_details(_, _), do: {:error, :provider_error}
    def suggest_addresses(_, _), do: {:ok, []}
    def suggest_places(query, options), do: search_places(query, options)
    def search_places("error", _), do: {:error, :provider_error}

    def search_places(query, options) do
      if owner = Application.get_env(:hamster_travel, :places)[:observer],
        do: send(owner, {:station_query, query, options})

      category =
        %{
          airport: "airport.international",
          train_station: "public_transport.train",
          bus_station: "public_transport.bus",
          ferry_terminal: "public_transport.ferry",
          transfer: "accommodation.hotel"
        }[options[:purpose]]

      {name, codes} =
        case query do
          "Frankfurt" ->
            {"Frankfurt Airport", ["EDDF", "FRA"]}

          "EDXY" ->
            {"Example Airfield", ["EDXY"]}

          _ ->
            {"#{query} terminal",
             if(options[:purpose] == :airport, do: [String.upcase(query)], else: [])}
        end

      terminal = %PlaceSuggestion{
        name: name,
        airport_codes: codes,
        address: "SECRET STREET 123, City",
        category: category,
        kind: "amenity",
        lat: 52.36,
        lon: 13.50,
        provider_id: query
      }

      {:ok, [terminal, %{terminal | lat: 52.3601, provider_id: "#{query}-platform"}]}
    end
  end

  setup %{conn: conn} do
    config = Application.get_env(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.merge(config, provider: Provider, observer: self())
    )

    on_exit(fn -> Application.put_env(:hamster_travel, :places, config) end)
    geonames_fixture()
    user = user_fixture()
    trip = trip_fixture(user, %{})
    berlin = Geo.find_city_by_geonames_id("2950159")
    hamburg = Geo.find_city_by_geonames_id("2911298")
    conn = log_in_user(conn, user)
    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}")
    view |> element("tr:first-child td a", "Add transfer") |> render_click()
    %{view: view, trip: trip, berlin: berlin, hamburg: hamburg}
  end

  defp form_selector, do: "form[id^=transfer-form-]"
  defp root(endpoint), do: "[phx-hook=LocationInput][id^=transfer-#{endpoint}-station-]"

  defp params(berlin, hamburg, mode \\ "flight") do
    %{
      "transport_mode" => mode,
      "departure_city" => Jason.encode!(%{id: berlin.id, country: "DE"}),
      "arrival_city" => Jason.encode!(%{id: hamburg.id, country: "DE"}),
      "departure_time" => "08:15",
      "arrival_time" => "10:45",
      "plus_one_day" => "true",
      "departure_station" => "BER",
      "arrival_station" => "HAM",
      "day_index" => "0",
      "carrier" => "Keep carrier",
      "vessel_number" => "HT42",
      "note" => "<p>Keep booking notes</p>",
      "expense" => %{"price" => %{"amount" => "120", "currency" => "EUR"}}
    }
  end

  defp select(view, endpoint, query, params) do
    view |> element(root(endpoint)) |> render_hook("suggest", %{query: query, revision: 1})
    render_async(view)

    [key] =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#{root(endpoint)} [data-location-option]")
      |> Floki.attribute("data-location-key")

    view
    |> element(root(endpoint))
    |> render_hook("select_location", %{
      query: query,
      revision: 1,
      key: key,
      form: Plug.Conn.Query.encode(%{"transfer" => params})
    })

    render(view)
  end

  test "all transport modes show station names in city tooltips", %{
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    for mode <- ~w(train bus boat car taxi flight) do
      transfer = %Planning.Transfer{
        id: 123,
        expense: nil,
        transport_mode: mode,
        departure_city: berlin,
        arrival_city: hamburg,
        departure_time: ~U[1970-01-01 08:15:00Z],
        arrival_time: ~U[1970-01-01 10:45:00Z],
        departure_station: "Berlin Hauptbahnhof",
        arrival_station: "Hamburg Hauptbahnhof"
      }

      html = render_transfer(transfer, trip)
      document = Floki.parse_document!(html)

      for {endpoint, city, station} <- [
            {:departure, "Berlin", transfer.departure_station},
            {:arrival, "Hamburg", transfer.arrival_station}
          ] do
        selector = "[data-transfer-endpoint=#{endpoint}]"
        button = Floki.find(document, selector <> " button")
        tooltip = Floki.find(document, selector <> " [role=tooltip]")
        assert button |> Floki.text() |> String.trim() == city
        assert tooltip |> Floki.text() |> String.trim() == station
        assert Floki.attribute(button, "aria-describedby") == Floki.attribute(tooltip, "id")
      end
    end
  end

  test "endpoints without station names display plain city names", %{
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    transfer = %Planning.Transfer{
      id: 123,
      expense: nil,
      transport_mode: "train",
      departure_city: berlin,
      arrival_city: hamburg,
      departure_time: ~U[1970-01-01 08:15:00Z],
      arrival_time: ~U[1970-01-01 10:45:00Z],
      departure_station: nil,
      arrival_station: ""
    }

    document = transfer |> render_transfer(trip) |> Floki.parse_document!()
    assert Floki.find(document, "[data-transfer-endpoint] button") == []
    assert Floki.find(document, "[data-transfer-endpoint] [role=tooltip]") == []

    assert document
           |> Floki.find("[data-transfer-endpoint=departure]")
           |> Floki.text()
           |> String.trim() == "Berlin"

    assert document
           |> Floki.find("[data-transfer-endpoint=arrival]")
           |> Floki.text()
           |> String.trim() == "Hamburg"
  end

  defp render_transfer(transfer, trip) do
    render_component(HamsterTravelWeb.Planning.Transfer,
      id: "transfer-tooltip-test",
      transfer: transfer,
      trip: Planning.get_trip!(trip.id),
      currency_options: [],
      display_currency: "EUR"
    )
  end

  test "selection keeps the form name-only and persists both endpoints and the booking draft", %{
    view: view,
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    draft = params(berlin, hamburg)
    view |> form(form_selector()) |> render_change(transfer: draft)
    select(view, :departure, "BER", draft)
    assert_receive {:station_query, "BER", options}
    assert options[:purpose] == :airport
    assert options[:bias] == {berlin.lat, berlin.lon}
    draft = Map.put(draft, "departure_station", "BER terminal")
    select(view, :arrival, "HAM", draft)
    refute render(view) =~ "SECRET STREET"
    refute has_element?(view, "input[name*='address']")
    saved = Map.put(draft, "arrival_station", "HAM terminal")
    view |> form(form_selector()) |> render_submit(transfer: saved)
    [transfer] = Planning.list_transfers(trip)
    assert transfer.departure_location.location_provider_id == "BER"
    assert transfer.arrival_location.location_provider_id == "HAM"
    assert is_nil(transfer.departure_location.address)
    assert transfer.note =~ "Keep booking notes"
    assert transfer.expense.price == Money.new(:EUR, "120")
    assert transfer.carrier == "Keep carrier"
    assert DateTime.to_date(transfer.departure_time) == ~D[1970-01-02]
  end

  test "bus and ferry inputs search the selected mode and save free-form names", %{
    view: view,
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    for {mode, purpose} <- [{"bus", :bus_station}, {"boat", :ferry_terminal}] do
      draft = params(berlin, hamburg, mode)
      view |> form(form_selector()) |> render_change(transfer: draft)

      query = "#{mode} Terminal"

      view
      |> element(root(:departure))
      |> render_hook("suggest", %{query: query, revision: 1})

      render_async(view)
      assert_receive {:station_query, ^query, options}
      assert options[:purpose] == purpose
      assert has_element?(view, "#{root(:departure)} [data-location-option]", "#{query} terminal")
      refute render(view) =~ "SECRET STREET"
    end

    view |> form(form_selector()) |> render_submit(transfer: params(berlin, hamburg, "bus"))
    [transfer] = Planning.list_transfers(trip)
    assert transfer.departure_station == "BER"
    assert transfer.arrival_station == "HAM"
    assert is_nil(transfer.departure_location)
    assert is_nil(transfer.arrival_location)
  end

  test "selected airports save with IATA prefixes and ICAO fallback while retaining coordinates",
       %{
         view: view,
         trip: trip,
         berlin: berlin,
         hamburg: hamburg
       } do
    draft = params(berlin, hamburg)
    view |> form(form_selector()) |> render_change(transfer: draft)
    select(view, :departure, "Frankfurt", draft)
    departure = "FRA — Frankfurt Airport"
    assert has_element?(view, "input[name='transfer[departure_station]'][value='#{departure}']")
    draft = Map.put(draft, "departure_station", departure)
    select(view, :arrival, "EDXY", draft)
    arrival = "EDXY — Example Airfield"
    assert has_element?(view, "input[name='transfer[arrival_station]'][value='#{arrival}']")

    view
    |> form(form_selector())
    |> render_submit(transfer: Map.put(draft, "arrival_station", arrival))

    [transfer] = Planning.list_transfers(trip)
    assert transfer.departure_station == departure
    assert transfer.arrival_station == arrival
    assert transfer.departure_location.location_provider_id == "Frankfurt"
    assert transfer.arrival_location.location_provider_id == "EDXY"
    assert has_element?(view, "[data-transfer-endpoint=departure] [data-airport-code]", "FRA")
    assert has_element?(view, "[data-transfer-endpoint=arrival] [data-airport-code]", "EDXY")
  end

  test "editing a selected station invalidates only that endpoint", %{
    view: view,
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    draft = params(berlin, hamburg)
    view |> form(form_selector()) |> render_change(transfer: draft)
    select(view, :departure, "BER", draft)
    draft = Map.put(draft, "departure_station", "BER terminal")
    select(view, :arrival, "HAM", draft)

    saved =
      draft
      |> Map.put("departure_station", "Meet by the taxi rank")
      |> Map.put("arrival_station", "HAM terminal")

    view |> form(form_selector()) |> render_submit(transfer: saved)
    [transfer] = Planning.list_transfers(trip)
    assert is_nil(transfer.departure_location)
    assert transfer.arrival_location.location_provider_id == "HAM"
  end

  test "station search uses the endpoint city and can expand worldwide", %{
    view: view,
    berlin: berlin,
    hamburg: hamburg
  } do
    view |> form(form_selector()) |> render_change(transfer: params(berlin, hamburg, "bus"))

    view
    |> element(root(:departure))
    |> render_hook("suggest", %{query: "Nearby terminal", revision: 1})

    render_async(view)
    assert_receive {:station_query, "Nearby terminal", options}
    assert options[:country_codes] == ["DE"]
    assert options[:bias] == {berlin.lat, berlin.lon}
    assert options[:city] == berlin.name

    view |> element("#{root(:departure)} [data-location-scope]") |> render_click()

    view
    |> element(root(:departure))
    |> render_hook("suggest", %{query: "Worldwide terminal", revision: 2})

    render_async(view)
    assert has_element?(view, "#{root(:departure)} [data-location-scope]", "Search nearby")
    assert_receive {:station_query, "Worldwide terminal", worldwide}
    assert worldwide[:country_codes] == []
    assert is_nil(worldwide[:bias])
    assert is_nil(worldwide[:city])
    refute render(view) =~ "SECRET STREET"
  end

  test "failed search and forged coordinates still allow ordinary free text", %{
    view: view,
    trip: trip,
    berlin: berlin,
    hamburg: hamburg
  } do
    draft = params(berlin, hamburg)
    view |> form(form_selector()) |> render_change(transfer: draft)
    view |> element(root(:departure)) |> render_hook("suggest", %{query: "error", revision: 1})
    render_async(view)
    assert has_element?(view, "#{root(:departure)} [role=status]", "Search is unavailable")

    forged =
      Map.put(draft, "departure_location", %{
        "lat" => 10,
        "lon" => 20,
        "location_source" => "manual"
      })

    view |> form(form_selector()) |> render_submit(transfer: forged)
    [transfer] = Planning.list_transfers(trip)
    assert is_nil(transfer.departure_location)
  end
end
