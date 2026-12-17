defmodule HamsterTravelWeb.Planning.PlaceInputsTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravel.Planning

  defmodule SearchProvider do
    @behaviour HamsterTravel.Places.PlaceSearch
    def available?, do: true

    def place_details(id, options) do
      if owner = Application.get_env(:hamster_travel, :places)[:observer],
        do: send(owner, {:details, id, options})

      case Application.get_env(:hamster_travel, :places)[:details_result] do
        nil ->
          {:ok, %HamsterTravel.Places.PlaceDetails{}}

        {:delay, owner} ->
          send(owner, {:details_task, self()})

          receive do
            {:complete, result} -> result
          end

        result ->
          result
      end
    end

    def suggest_places(query, options) do
      if owner = Application.get_env(:hamster_travel, :places)[:observer],
        do: send(owner, {:lookup, query, options})

      prefix_result(query, options)
    end

    def search_places("slow", _),
      do: {:ok, [%{suggestion() | name: "Full match", provider_id: "full", importance: 1.0}]}

    def search_places("refine", _) do
      owner = Application.fetch_env!(:hamster_travel, :places)[:observer]
      send(owner, {:refinement_started, self()})

      receive do
        :finish_refinement ->
          {:ok, [%{suggestion() | name: "Louvre Palace", provider_id: "palace", importance: 1.0}]}
      end
    end

    def search_places("full error", _), do: {:error, :provider_error}
    def search_places(query, options), do: prefix_result(query, options)

    defp prefix_result("slow", _) do
      Process.sleep(75)
      {:ok, [suggestion()]}
    end

    defp prefix_result("error", _), do: {:error, :provider_error}

    defp prefix_result("Universal Studios Japan", _),
      do: {:ok, [%{suggestion() | name: "ユニバーサル・スタジオ・ジャパン"}]}

    defp prefix_result("Don Quijote Dotonbori", _) do
      {:ok,
       [
         %{
           suggestion()
           | name: "Don Quijote",
             address_details: "北辰橋筋, Chūō Ward, Osaka, Japan",
             category: "commercial.department_store"
         }
       ]}
    end

    defp prefix_result(query, _options) do
      language = if query == "English fallback", do: "en"
      {:ok, [%{suggestion() | language: language}]}
    end

    def suggest_addresses(_query, _),
      do: {:ok, [%{suggestion() | name: "5 Rue de Rivoli", kind: "building"}]}

    defp suggestion do
      %PlaceSuggestion{
        name: "Louvre Museum",
        address: "5 Rue de Rivoli, Paris",
        lat: 48.86,
        lon: 2.33,
        provider_id: "museum-1",
        category: "entertainment.museum",
        address_details: "Paris, France",
        importance: 0.7,
        kind: "amenity"
      }
    end
  end

  setup %{conn: conn} do
    previous = Application.get_env(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.put(previous, :provider, SearchProvider)
    )

    on_exit(fn -> Application.put_env(:hamster_travel, :places, previous) end)
    user = user_fixture()
    trip = trip_fixture(user, %{})
    conn = log_in_user(conn, user)
    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
    view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()
    %{view: view, trip: trip, conn: conn}
  end

  defp form_selector, do: "form[id*='activity-form-new-activity-new-0']"
  defp input_selector(mode), do: "div[phx-hook=LocationInput][id^='activity-#{mode}-location-']"

  defp suggest(view, mode, query, revision \\ 1) do
    view
    |> element(input_selector(mode))
    |> render_hook("suggest", %{query: query, revision: revision})

    render_async(view)
  end

  defp select(view, mode, query, params, revision \\ 1) do
    encoded = Plug.Conn.Query.encode(%{"activity" => params})

    key =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#{input_selector(mode)} [data-location-option]")
      |> Floki.attribute("data-location-key")
      |> List.first()

    view
    |> element(input_selector(mode))
    |> render_hook("select_location", %{
      key: key || "stale",
      query: query,
      revision: revision,
      form: encoded
    })

    render(view)
  end

  defp params(name \\ "Louv") do
    %{
      "name" => name,
      "location" => %{"address" => ""},
      "description" => "<p>Keep my notes</p>",
      "priority" => "3",
      "day_index" => "0",
      "expense" => %{"price" => %{"amount" => "45", "currency" => "EUR"}}
    }
  end

  defp use_details(result) do
    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :details_result, result))
  end

  defp details do
    %HamsterTravel.Places.PlaceDetails{
      website: "https://www.louvre.fr/",
      opening_hours: "Mo,We-Su 09:00-18:00; Tu off",
      introduction: "The Louvre is a museum in Paris.",
      wikipedia_url: "https://en.wikipedia.org/wiki/Louvre"
    }
  end

  test "selection fills an empty description and website, and keeps both editable", %{
    view: view,
    trip: trip
  } do
    use_details({:ok, details()})
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", Map.put(params(), "description", "<p><br></p>"))
    render_async(view)
    assert has_element?(view, "input[name='activity[link]'][value='https://www.louvre.fr/']")
    assert_push_event(view, "place_details", %{description: description})
    assert description =~ "The Louvre is a museum in Paris."
    assert description =~ "Opening hours"
    assert description =~ "Tue closed"
    assert description =~ "Wikipedia"
    assert Planning.list_activities(trip) == []

    saved =
      Map.merge(params("Louvre Museum"), %{
        "location" => %{"address" => "5 Rue de Rivoli, Paris"},
        "description" => description <> "<p>Our notes</p>",
        "link" => "https://www.louvre.fr/en/tickets"
      })

    view |> form(form_selector()) |> render_submit(activity: saved)
    [activity] = Planning.list_activities(trip)
    assert activity.description =~ "Our notes"
    assert activity.link == "https://www.louvre.fr/en/tickets"
  end

  test "selection keeps existing notes and a custom link", %{view: view} do
    use_details({:ok, details()})
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", Map.put(params(), "link", "https://my-tickets.example"))
    render_async(view)
    refute has_element?(view, "[role=status]", "Loading place details")
    refute has_element?(view, "input[data-editor-input][value*='Opening hours']")
    assert has_element?(view, "input[name='activity[link]'][value='https://my-tickets.example']")
  end

  test "dropdowns show readable names and address components before selection", %{view: view} do
    suggest(view, "name", "Don Quijote Dotonbori")
    assert has_element?(view, "[role=option]", "Don Quijote")
    assert has_element?(view, "[role=option]", "Shop · Chūō Ward, Osaka, Japan")
    assert has_element?(view, "[role=option] .hero-shopping-bag[aria-hidden=true]")
    refute has_element?(view, "[role=option]", "北辰橋筋")

    suggest(view, "name", "Universal Studios Japan", 2)
    assert has_element?(view, "[role=option]", "ユニバーサル・スタジオ・ジャパン")
    refute has_element?(view, "[role=option]", "Name translation unavailable")
  end

  test "an input reuses an observed English fallback for later queries", %{conn: conn} do
    user = user_fixture()
    {:ok, user} = HamsterTravel.Accounts.update_user_locale(user, "ru")
    trip = trip_fixture(user, %{})
    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :observer, self()))
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")
    view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()
    suggest(view, "name", "English fallback")
    assert_receive {:lookup, "English fallback", original}
    assert original[:language] == "ru"
    suggest(view, "name", "More text", 2)
    assert_receive {:lookup, "More text", subsequent}
    assert subsequent[:language] == "en"
  end

  test "selection uses an English fallback name while keeping filled notes and link", %{
    view: view
  } do
    use_details({:ok, %{details() | name: "Universal Studios Japan"}})
    suggest(view, "name", "Universal Studios Japan")

    select(
      view,
      "name",
      "Universal Studios Japan",
      Map.put(params(), "link", "https://my-tickets.example")
    )

    render_async(view)
    assert has_element?(view, "input[name='activity[name]'][value='Universal Studios Japan']")
    assert has_element?(view, "input[name='activity[link]'][value='https://my-tickets.example']")

    assert_push_event(view, "place_details", %{
      replacement_name: "Universal Studios Japan",
      description: "",
      website: nil
    })
  end

  test "editing a previously selected place fills its empty fields", %{conn: conn, trip: trip} do
    use_details({:ok, %{details() | name: "Louvre Museum"}})

    {:ok, activity} =
      Planning.create_activity(trip, %{
        name: "家族でルーヴル",
        location: %{
          address: "5 Rue de Rivoli, Paris",
          lat: 48.86,
          lon: 2.33,
          location_source: "geoapify_place",
          location_provider_id: "museum-1"
        },
        day_index: 0,
        priority: 3
      })

    {:ok, edit_view, _} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
    edit_view |> element("[data-activity-id='#{activity.id}'] [phx-click=edit]") |> render_click()
    render_async(edit_view)
    assert has_element?(edit_view, "input[name='activity[name]'][value='家族でルーヴル']")
    assert has_element?(edit_view, "input[name='activity[link]'][value='https://www.louvre.fr/']")
    assert_push_event(edit_view, "place_details", %{description: description})
    assert description =~ "The Louvre is a museum in Paris."
    assert Planning.get_activity!(activity.id).description == nil
  end

  test "typing during a details request preserves the latest notes and link", %{view: view} do
    use_details({:delay, self()})
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", Map.put(params(), "description", ""))
    assert_receive {:details_task, task}
    assert has_element?(view, "[role=status]", "Loading place details")

    changed =
      Map.merge(params("Louvre Museum"), %{
        "location" => %{"address" => "5 Rue de Rivoli, Paris"},
        "description" => "<p>Just typed</p>",
        "link" => "https://my-tickets.example"
      })

    view |> form(form_selector()) |> render_change(activity: changed)
    send(task, {:complete, {:ok, details()}})
    render_async(view)
    assert_push_event(view, "place_details", %{description: "", website: nil})
    assert has_element?(view, "input[name='activity[link]'][value='https://my-tickets.example']")
  end

  test "changed place text prevents late details from filling the draft", %{view: view} do
    use_details({:delay, self()})
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", Map.put(params(), "description", ""))
    assert_receive {:details_task, task}
    view |> form(form_selector()) |> render_change(activity: params("Another museum"))
    send(task, {:complete, {:ok, details()}})
    render_async(view)
    refute has_element?(view, "input[name='activity[link]'][value='https://www.louvre.fr/']")
    refute has_element?(view, "input[data-editor-input][value*='Opening hours']")
  end

  test "a details failure leaves selection and manual saving usable", %{view: view, trip: trip} do
    use_details({:error, :provider_error})
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", Map.put(params(), "description", ""))
    render_async(view)
    refute has_element?(view, "[role=status]", "Loading place details")

    view
    |> form(form_selector())
    |> render_submit(
      activity: put_in(params("Louvre Museum"), ["location", "address"], "5 Rue de Rivoli, Paris")
    )

    assert [%{name: "Louvre Museum"}] = Planning.list_activities(trip)
  end

  test "place selection fills the draft while preserving notes and cost, then saves location", %{
    view: view,
    trip: trip
  } do
    suggest(view, "name", "Louv")
    assert has_element?(view, "[role=option]", "Louvre Museum")
    select(view, "name", "Louv", params())
    assert has_element?(view, "input[name='activity[name]'][value='Louvre Museum']")

    assert has_element?(
             view,
             "input[name='activity[location][address]'][value='5 Rue de Rivoli, Paris']"
           )

    assert has_element?(view, "input[name='activity[expense][price][amount]'][value='45']")
    assert Planning.list_activities(trip) == []

    saved =
      Map.merge(params(), %{
        "name" => "Louvre with kids",
        "location" => %{"address" => "5 Rue de Rivoli, Paris"}
      })

    view |> form(form_selector()) |> render_submit(activity: saved)
    [activity] = Planning.list_activities(trip)
    assert activity.name == "Louvre with kids"
    assert activity.location.lat == 48.86
    assert activity.location.location_source == :geoapify_place
    assert activity.description == "<p>Keep my notes</p>"
    assert Money.equal?(activity.expense.price, Money.new(:EUR, 45))
  end

  test "address selection preserves a custom name and cancellation does not write", %{
    view: view,
    trip: trip
  } do
    suggest(view, "address", "5 Rue")

    select(view, "address", "5 Rue", %{
      params("Picnic with family")
      | "location" => %{"address" => "5 Rue"}
    })

    assert has_element?(view, "input[name='activity[name]'][value='Picnic with family']")
    view |> element("#{form_selector()} .hidden button[phx-click=cancel]") |> render_click()
    assert Planning.list_activities(trip) == []
  end

  test "late form validation preserves suggestions for the same query", %{view: view} do
    for {mode, field, query} <- [{"name", "name", "Louv"}, {"address", "address", "5 Rue"}] do
      suggest(view, mode, query)
      assert has_element?(view, "#{input_selector(mode)} [data-location-option]")

      path = if field == "address", do: ["location", "address"], else: [field]
      attrs = put_in(params(), path, query)
      view |> form(form_selector()) |> render_change(activity: attrs)
      assert has_element?(view, "#{input_selector(mode)} [data-location-option]")

      view
      |> form(form_selector())
      |> render_change(activity: put_in(attrs, path, "Different text"))

      refute has_element?(view, "#{input_selector(mode)} [data-location-option]")
    end
  end

  test "stale selections are rejected and failures preserve free text", %{view: view, trip: trip} do
    suggest(view, "name", "Louv", 1)
    suggest(view, "name", "Notre", 2)
    select(view, "name", "Louv", params(), 1)
    refute has_element?(view, "input[name='activity[name]'][value='Louvre Museum']")
    suggest(view, "name", "error", 3)
    assert has_element?(view, "[role=status]", "You can still enter text")
    view |> form(form_selector()) |> render_submit(activity: params("Beach afternoon"))
    [activity] = Planning.list_activities(trip)
    assert activity.name == "Beach afternoon"
    assert is_nil(activity.location)
  end

  test "editing selected address text drops the selected point", %{view: view, trip: trip} do
    suggest(view, "name", "Louv")
    select(view, "name", "Louv", params())

    saved =
      Map.merge(params("Different place"), %{"location" => %{"address" => "Somewhere else"}})

    view |> form(form_selector()) |> render_submit(activity: saved)
    [activity] = Planning.list_activities(trip)
    assert is_nil(activity.location.lat)
    assert is_nil(activity.location.location_source)
  end

  test "unconfigured search quietly leaves ordinary activity entry available", %{
    conn: conn,
    trip: trip
  } do
    config = Application.get_env(:hamster_travel, :places)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.merge(config, provider: HamsterTravel.Places.GeoapifySearch, api_key: nil)
    )

    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
    view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()
    assert has_element?(view, "#{input_selector("name")}[data-search-enabled=false]")
    refute has_element?(view, "#{input_selector("name")} [role=status]")
    view |> form(form_selector()) |> render_submit(activity: params("Picnic"))
    assert [%{name: "Picnic", location: nil}] = Planning.list_activities(trip)
  end

  test "submitted location metadata cannot replace a server-confirmed selection", %{
    view: view,
    trip: trip
  } do
    forged =
      Map.merge(params("Picnic"), %{
        "location" => %{
          "lat" => "10",
          "lon" => "20",
          "location_source" => "geoapify_place",
          "location_provider_id" => "forged"
        }
      })

    view |> form(form_selector()) |> render_submit(activity: forged)

    assert [%{name: "Picnic", location: nil}] =
             Planning.list_activities(trip)
  end

  test "suggestions appear after refinement completes and can be selected", %{
    view: view,
    trip: trip
  } do
    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :observer, self()))

    view
    |> element(input_selector("name"))
    |> render_hook("suggest", %{query: "refine", revision: 1})

    assert_receive {:refinement_started, task}
    assert has_element?(view, "#{input_selector("name")} [role=status]", "Searching")
    assert has_element?(view, "#{input_selector("name")} input[aria-busy=true]")
    refute has_element?(view, "[data-location-option]")

    send(task, :finish_refinement)
    render_async(view)

    assert has_element?(
             view,
             "#{input_selector("name")} [data-location-option='0']",
             "Louvre Palace"
           )

    assert has_element?(
             view,
             "#{input_selector("name")} [data-location-option='1']",
             "Louvre Museum"
           )

    refute has_element?(view, "#{input_selector("name")} input[aria-busy=true]")

    select(view, "name", "refine", params())

    view
    |> form(form_selector())
    |> render_submit(
      activity:
        Map.merge(params("Museum"), %{"location" => %{"address" => "5 Rue de Rivoli, Paris"}})
    )

    assert [%{location: %{location_provider_id: "palace"}}] = Planning.list_activities(trip)
  end

  test "failed refinement publishes useful autocomplete results", %{view: view} do
    suggest(view, "name", "full error")
    assert has_element?(view, "[data-location-option]", "Louvre Museum")
    refute has_element?(view, "#{input_selector("name")} [role=status]", "unavailable")
  end

  test "dismissed refinement cannot replace a later query", %{view: view} do
    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :observer, self()))

    view
    |> element(input_selector("name"))
    |> render_hook("suggest", %{query: "refine", revision: 1})

    assert_receive {:refinement_started, task}
    view |> element(input_selector("name")) |> render_hook("dismiss", %{})
    suggest(view, "name", "Fresh query", 2)
    send(task, :finish_refinement)
    assert has_element?(view, "[data-location-option]", "Louvre Museum")
    refute has_element?(view, "[data-location-option]", "Louvre Palace")
  end

  test "trip destinations scope name search and worldwide search can be toggled", %{
    conn: conn,
    trip: trip
  } do
    geonames_fixture()
    country = country_fixture()
    region = region_fixture(country)
    city = city_fixture(country, region)

    assert {:ok, _} =
             Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 0})

    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :observer, self()))
    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
    view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()
    suggest(view, "name", "Louvre")
    assert_receive {:lookup, "Louvre", options}
    assert options[:country_codes] == ["FR"]
    assert options[:bias] == {48.8566, 2.3522}
    assert options[:city] == city.name
    assert has_element?(view, "[data-location-option]", "Museum · Paris, France")
    view |> element("#{input_selector("name")} [data-location-scope]") |> render_click()
    suggest(view, "name", "Louvre", 2)
    assert_receive {:lookup, "Louvre", worldwide}
    assert worldwide[:country_codes] == []
    assert worldwide[:bias] == nil
    assert worldwide[:city] == nil
    assert has_element?(view, "[data-location-scope]", "Search trip destinations")

    view |> form(form_selector()) |> render_change(activity: params("Berlin"))
    suggest(view, "name", "Berlin", 3)
    assert_receive {:lookup, "Berlin", edited}
    assert edited[:country_codes] == []
    assert edited[:bias] == nil
  end

  test "a completed refinement waits for late autocomplete results", %{view: view} do
    view
    |> element(input_selector("name"))
    |> render_hook("suggest", %{query: "slow", revision: 1})

    render_async(view)

    assert has_element?(
             view,
             "#{input_selector("name")} [data-location-option='0']",
             "Full match"
           )

    assert has_element?(
             view,
             "#{input_selector("name")} [data-location-option='1']",
             "Louvre Museum"
           )
  end

  test "multiple destination countries are retained without choosing an arbitrary city bias", %{
    conn: conn,
    trip: trip
  } do
    geonames_fixture()
    country = country_fixture()
    region = region_fixture(country)
    paris = city_fixture(country, region)
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

    for city <- [paris, berlin] do
      assert {:ok, _} =
               Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 0})
    end

    config = Application.get_env(:hamster_travel, :places)
    Application.put_env(:hamster_travel, :places, Keyword.put(config, :observer, self()))
    {:ok, view, _} = live(conn, ~p"/trips/#{trip.slug}?tab=activities")
    view |> element("#activity-new-0 [phx-click='add_activity']") |> render_click()
    suggest(view, "name", "Museum")
    assert_receive {:lookup, "Museum", options}
    assert Enum.sort(options[:country_codes]) == ["DE", "FR"]
    assert options[:bias] == nil
    assert options[:city] == nil
  end
end
