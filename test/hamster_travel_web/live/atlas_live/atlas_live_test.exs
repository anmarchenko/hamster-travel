defmodule HamsterTravelWeb.AtlasLiveTest do
  use HamsterTravelWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Geo, Planning, Repo, Social}
  alias HamsterTravel.Geo.TouristVisas
  alias HamsterTravel.Planning.Trip
  alias HamsterTravelWeb.AtlasLive.{Cover, Reader}
  alias HamsterTravelWeb.AtlasLive.Plug, as: PlugDiagram
  alias HamsterTravelWeb.Cldr

  test "daily budget shows the preferred currency and preserves the original amount on conversion" do
    essentials = Geo.travel_essentials("AT")
    book = %{title: "Austria", country: %{iso: "AT"}}
    original = Cldr.format_money(100, :EUR)

    for currency <- ["USD", "EUR", "JPY"] do
      html =
        render_component(&Reader.planning/1,
          book: book,
          essentials: %{essentials | budget: {Money.new!(:EUR, 100), "austria"}},
          display_currency: currency
        )

      budget = html |> Floki.parse_fragment!() |> Floki.find("#atlas-budget .atlas-highlight")

      if currency == "USD" do
        assert Floki.text(budget, deep: false) |> String.trim() == Cldr.format_money(110, :USD)
        assert Floki.text(Floki.find(budget, ".hidden")) |> String.trim() == original
      else
        # Test rates omit JPY, so that selection exercises the missing-rate fallback.
        assert Floki.text(budget) |> String.trim() == original
        assert Floki.find(budget, ".hidden") == []
      end
    end
  end

  test "all fifteen plug diagrams have distinct pin layouts and captions" do
    drawings =
      for letter <- ?A..?O do
        type = <<letter>>
        html = render_component(&PlugDiagram.diagram/1, type: type) |> Floki.parse_fragment!()
        assert Floki.text(Floki.find(html, "figcaption")) == "Type " <> type
        Floki.find(html, "svg") |> Floki.raw_html()
      end

    assert length(Enum.uniq(drawings)) == 15
  end

  test "only confirmed normal precautions without regional warnings show Safe" do
    for {level, regional, expected} <- [
          {"normal", false, "Safe · normal precautions"},
          {"normal", true, "Regional warnings"},
          {"caution", true, "Exercise a high degree of caution."},
          {"avoid_nonessential", false, "Avoid non-essential travel."},
          {"avoid", false, "Avoid all travel."},
          {nil, false, "Check the latest guidance"}
        ] do
      report = if level, do: %{level: level, regional?: regional, checked: ~D[2026-12-30]}

      html =
        render_component(&Reader.arrival/1,
          book: %{title: "Japan", country: %{iso: "JP"}},
          essentials: %{Geo.travel_essentials("JP") | advisory: report}
        )

      advice = html |> Floki.parse_fragment!() |> Floki.find("#atlas-advice") |> Floki.text()
      assert advice =~ expected
      assert advice =~ "Safe" == (level == "normal" and not regional)
      assert advice =~ "Canada’s advice by region" == regional
      assert advice =~ "2026-12-30" == is_map(report)
    end
  end

  test "visa summaries show the stay limit or a dash without follow-up prompts" do
    [russian, german] = TouristVisas.for_country("TR", TouristVisas.reviewed("RU"))
    visas = [%{russian | rule: "turkey"}, %{german | rule: nil, reviewed: nil}]
    essentials = %{Geo.travel_essentials("TR") | visas: visas}

    for {locale, summary} <- [
          {"ru", "До 60 дней без визы за поездку."},
          {"en", "Visa-free for up to 60 days per visit."}
        ] do
      Gettext.with_locale(HamsterTravel.Utilities.Gettext, locale, fn ->
        html = render_component(&Reader.arrival/1, book: %{title: "TR"}, essentials: essentials)
        document = Floki.parse_fragment!(html)
        assert Floki.text(Floki.find(document, "#atlas-visa-RU p")) == summary
        assert Floki.text(Floki.find(document, "#atlas-visa-DE p")) == "—"
      end)
    end
  end

  test "every reviewed rule renders with the right passport and its source" do
    entries = File.read!("priv/atlas/visas.json") |> Jason.decode!()

    for iso <- Map.keys(entries) do
      visas =
        for code <- ~w(RU DE) do
          TouristVisas.for_country(iso, TouristVisas.reviewed(code))
          |> Enum.find(&(&1.passport == code))
        end

      essentials = %{Geo.travel_essentials(iso) | visas: visas}

      html =
        render_component(&Reader.arrival/1,
          book: %{title: iso, country: %{iso: iso}},
          essentials: essentials
        )

      for visa <- visas do
        assert html =~ "atlas-visa-#{visa.passport}"
        if visa.rule != "home", do: assert(html =~ visa.source)
      end
    end
  end

  test "requires a login for both the shelves and a guide", %{conn: conn} do
    for path <- [~p"/atlas", ~p"/atlas/DE"] do
      assert {:error, {:redirect, %{to: "/users/log_in"}}} = live(conn, path)
    end
  end

  describe "atlas" do
    setup do
      geonames_fixture()
      :ok
    end

    test "every atlas entry has its own illustration" do
      codes = Geo.list_country_iso_codes()

      illustrations =
        for iso <- codes do
          scene = Cover.scene(iso)
          assert scene == String.downcase(iso)

          :hamster_travel
          |> Application.app_dir("priv/static/images/atlas/#{scene}.svg")
          |> File.read!()
          |> String.replace(~r/<title>.*?<\/title>/, "")
        end

      assert length(Enum.uniq(illustrations)) == length(codes)
    end

    test "shelves every country once by continent and features eight distinct books", %{
      conn: conn
    } do
      {:ok, view, html} = live(log_in_user(conn, user_fixture()), ~p"/atlas")
      doc = Floki.parse_document!(html)
      picks = Floki.attribute(doc, "#atlas-featured a", "id")

      assert length(picks) == 8
      assert length(Enum.uniq(picks)) == 8
      refute has_element?(view, "#atlas-featured .atlas-spine")
      refute has_element?(view, ".pc-pagination")

      for {code, countries} <- Enum.group_by(Geo.list_countries(), & &1.continent) do
        shelf = Floki.attribute(doc, "#continent-#{code} .atlas-upright", "id")
        assert Enum.sort(shelf) == Enum.sort(Enum.map(countries, &"book-#{&1.iso}"))
      end

      assert has_element?(view, "#continent-AS #book-JP .atlas-spine", "Japan")
      assert has_element?(view, "a#book-JP[href='/atlas/JP'] .atlas-spine img")
      refute has_element?(view, "a.atlas-book[target]")
      refute has_element?(view, ".atlas-spine a")

      flags =
        Floki.attribute(doc, ".atlas-spine > img:first-child[loading='lazy'][alt='']", "src")

      codes = Geo.list_country_iso_codes()

      assert Enum.sort(flags) ==
               Enum.sort(Enum.map(codes, &"https://flagcdn.com/#{String.downcase(&1)}.svg"))

      assert has_element?(view, "#book-JP img[src='/images/atlas/jp.svg']")
    end

    test "features upcoming plans and drafts first and returns to the same selection", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      paris = city_fixture(france, region_fixture(france))
      start = Date.add(Date.utc_today(), 10)
      plan = trip_fixture(user, %{start_date: start, end_date: Date.add(start, 2)})
      draft = trip_fixture(user, %{status: Trip.draft(), dates_unknown: true, duration: 3})

      for {trip, city} <- [{plan, berlin}, {draft, paris}] do
        {:ok, _} =
          Planning.create_destination(trip, %{city_id: city.id, start_day: 0, end_day: 1})
      end

      {:ok, view, html} = live(conn, ~p"/atlas")
      picks = html |> Floki.parse_document!() |> Floki.attribute("#atlas-featured a", "id")
      assert Enum.take(picks, 2) == ["featured-DE", "featured-FR"]
      assert length(Enum.uniq(picks)) == 8

      assert has_element?(view, "#featured-DE[href='/atlas/DE?shelf=featured']:not([target])")
      {:ok, guide, _} = live(conn, ~p"/atlas/DE?shelf=featured")
      assert has_element?(guide, ".atlas-navigation a[href='/atlas#featured-DE']")
      {:ok, _, html} = live(conn, ~p"/atlas")
      assert Floki.attribute(Floki.parse_document!(html), "#atlas-featured a", "id") == picks
    end

    test "keeps all eight planned countries ahead of drafts even beyond 90 days", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      planned = ~w(JP AT PL ES GB CA US AU)
      start = Date.add(Date.utc_today(), 180)
      plan = trip_fixture(user, %{start_date: start, end_date: Date.add(start, 9)})
      draft = trip_fixture(user, %{status: Trip.draft(), dates_unknown: true, duration: 10})

      add_destinations(draft, ~w(FR IT CH GR BR FI PT IN KR))
      add_destinations(plan, planned)
      assert Enum.sort(featured_codes(conn)) == Enum.sort(planned)

      add_destinations(plan, ["NZ"], 8)
      picks = featured_codes(conn)
      assert length(Enum.uniq(picks)) == 8
      assert picks -- (planned ++ ["NZ"]) == []
    end

    test "browses covers and keeps the filters when returning from a book", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas")

      assert has_element?(view, "header a[href='/atlas']", "World atlas")

      view |> form("#atlas-filter", q: "", continent: "EU") |> render_change()
      assert has_element?(view, "#atlas-results #book-IS .atlas-binding")
      refute has_element?(view, ".atlas-spine")
      refute has_element?(view, "#atlas-featured")

      view |> form("#atlas-filter", q: "ger", continent: "EU") |> render_change()
      assert_patch(view, "/atlas?q=ger&continent=EU")
      assert has_element?(view, "#book-DE", "Germany")
      assert has_element?(view, "#book-DE img[src='/images/atlas/de.svg']")
      refute has_element?(view, "#book-NE")

      assert has_element?(view, "#book-DE[href='/atlas/DE?q=ger&continent=EU']:not([target])")
      {:ok, guide, _} = live(conn, ~p"/atlas/DE?q=ger&continent=EU")
      assert has_element?(guide, "#atlas-guide h1", "Germany")
      assert has_element?(guide, ".atlas-frontispiece img[src='/images/atlas/de.svg']")
      assert has_element?(guide, "#atlas-guide dd", "EUR")
      assert has_element?(guide, "#atlas-guide dd", "German")
      assert has_element?(guide, "#atlas-population small", "17th in the world")
      assert has_element?(guide, "#atlas-area dd", "357,021 km²")
      assert has_element?(guide, "#atlas-area small", "63rd in the world")
      assert has_element?(guide, "#atlas-population small", "2nd in Europe")
      assert has_element?(guide, "#atlas-area small", "6th in Europe")
      assert has_element?(guide, "#atlas-density small", "13th in Europe")
      assert has_element?(guide, "#atlas-gdp small", "15th in Europe")

      assert has_element?(
               guide,
               ".atlas-page img[src='https://flagcdn.com/de.svg'][alt='Flag of Germany']"
             )

      refute has_element?(guide, "#atlas-guide ol")
      assert has_element?(guide, ".atlas-navigation a[href='/atlas?q=ger&continent=EU#book-DE']")
    end

    test "shows official languages once per language, without a three-language limit", %{
      conn: conn
    } do
      conn = log_in_user(conn, user_fixture())

      {:ok, view, _} = live(conn, ~p"/atlas/BA")
      assert has_element?(view, "#atlas-languages dt", "Official languages")
      assert has_element?(view, "#atlas-languages dd", ~r/^Bosnian, Croatian, Serbian$/)

      {:ok, view, _} = live(conn, ~p"/atlas/FR")
      assert has_element?(view, "#atlas-languages dt", ~r/^Official language$/)
      assert has_element?(view, "#atlas-languages dd", ~r/^French$/)

      {:ok, view, _} = live(conn, ~p"/atlas/SG")
      assert has_element?(view, "#atlas-languages dd", ~r/^English, Malay, Tamil, Chinese$/)

      {:ok, view, _} = live(conn, ~p"/atlas/ZA")
      assert has_element?(view, "#atlas-languages dd", "South African Sign Language")

      {:ok, view, _} = live(conn, ~p"/atlas/AU")
      refute has_element?(view, "#atlas-languages")
    end

    test "ranks each measure independently and preserves fractional areas", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/IS")
      assert has_element?(view, "#atlas-population small", "180th in the world")
      assert has_element?(view, "#atlas-area small", "108th in the world")

      assert has_element?(view, "#atlas-density small", "235th in the world")

      {:ok, view, _} = live(conn, ~p"/atlas/MT")
      assert has_element?(view, "#atlas-population small", "174th in the world")

      {:ok, view, _} = live(conn, ~p"/atlas/GQ")
      assert has_element?(view, "#atlas-area small", "146th in the world")

      {:ok, view, _} = live(conn, ~p"/atlas/VA")
      assert has_element?(view, "#atlas-area dd", "0.44 km²")
      assert has_element?(view, "#atlas-area small", "246th in the world")
    end

    test "shows a global GDP rank even in search, and no rank for missing data", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/DE?q=Germany")
      assert has_element?(view, "#atlas-gdp dt", "GDP per capita (2024)")
      assert has_element?(view, "#atlas-gdp dd", "US$55,113")
      assert has_element?(view, "#atlas-gdp small", "25th in the world")
      assert has_element?(view, ".atlas-source a[href*='unstats.un.org']", "UN Statistics")

      {:ok, view, _} = live(conn, ~p"/atlas/VA")
      assert has_element?(view, "#atlas-gdp dd[aria-label='Unavailable']", "—")
      refute has_element?(view, "#atlas-gdp small")
      refute has_element?(view, ".atlas-source a[href*='unstats.un.org']")
    end

    test "shows an empty state and clears the search", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas?q=Japan&continent=AF")
      assert has_element?(view, "#atlas-shelves p", "No countries found.")
      view |> element("#atlas-shelves a") |> render_click()
      assert has_element?(view, "#book-JP")
    end

    test "uses localized book titles, facts and flag descriptions", %{conn: conn} do
      conn = log_in_user(conn, user_fixture(%{locale: "ru"}))
      {:ok, view, _} = live(conn, ~p"/atlas/de")
      assert has_element?(view, "#atlas-guide h1", "Германия")
      assert has_element?(view, ".atlas-continent", "Западная Европа")
      assert has_element?(view, ".atlas-local-name", "Deutschland")
      assert has_element?(view, "#atlas-density dd", "232 чел./км²")
      assert has_element?(view, "#atlas-gdp dt", "ВВП на душу населения (2024)")
      assert has_element?(view, "#atlas-gdp small", "25-е место в мире")
      assert has_element?(view, "#atlas-gdp small", "15-е в Европе")
      assert has_element?(view, "#atlas-driving dd", "Правостороннее")
      assert has_element?(view, "#atlas-capital dt", "Столица")
      assert_capital_link(view, "Берлин", "Германия")
      assert has_element?(view, "#atlas-languages dt", "Официальный язык")
      assert has_element?(view, "#atlas-languages dd", ~r/^немецкий$/)
      assert has_element?(view, "#atlas-area dt", "Площадь")
      assert has_element?(view, "#atlas-area small", "63-е место в мире")
      assert has_element?(view, ".atlas-page img[alt='Флаг (Германия)']")
      assert has_element?(view, ".atlas-navigation", "Атлас мира")

      {:ok, view, _} = live(conn, ~p"/atlas/IS")
      assert has_element?(view, "#atlas-population small", "180-е место в мире")

      {:ok, view, _} = live(conn, ~p"/atlas/VA")
      assert has_element?(view, "#atlas-gdp dd[aria-label='Недоступно']", "—")
    end

    test "shows the flag above the facts and links to the next guide", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas/JP")
      assert has_element?(view, ".atlas-continent", "Eastern Asia")
      assert has_element?(view, ".atlas-local-name", "日本")
      assert has_element?(view, "#atlas-density dd", "335 people/km²")
      assert has_element?(view, "#atlas-density small", "40th in the world")
      assert has_element?(view, "#atlas-density small", "14th in Asia")
      assert has_element?(view, "#atlas-time-zones dd", "UTC+9")
      assert has_element?(view, "#atlas-driving dd", "Left")
      assert has_element?(view, ".atlas-codes dd", "+81")
      assert has_element?(view, ".atlas-codes dd", ".jp")
      assert has_element?(view, "#atlas-capital dt", "Capital")
      assert_capital_link(view, "Tokyo", "Japan")
      assert has_element?(view, "#atlas-guide dd", "JPY")

      assert has_element?(
               view,
               ".atlas-page > a[href='/atlas/JP'] > img[src='https://flagcdn.com/jp.svg']"
             )

      assert has_element?(view, ".atlas-navigation a[href='/atlas/JO']")
      refute has_element?(view, "a[href^='/atlas/'][target]")

      assert has_element?(view, ".atlas-navigation a[href='/atlas#book-JP']")
    end

    test "the last bookmark opens the traveller's journals in each destination country", %{
      conn: conn
    } do
      user = user_fixture()
      conn = log_in_user(conn, user)
      berlin = Geo.find_city_by_geonames_id("2950159")
      france = country_fixture()
      paris = city_fixture(france, region_fixture(france))
      trip = trip_fixture(user, %{name: "By train", status: Trip.finished()})

      for {city, day} <- [{berlin, 0}, {paris, 1}, {berlin, 2}] do
        {:ok, _} =
          Planning.create_destination(trip, %{city_id: city.id, start_day: day, end_day: day})
      end

      Repo.insert!(%Planning.Journal{
        trip_id: trip.id,
        document: %{"cover" => "train", "opening" => %{"title" => %{"en" => "Two capitals"}}},
        illustrations: %{"train" => "painted-train"}
      })

      {:ok, view, _} = live(conn, ~p"/atlas/DE?q=ger&page=arrival")

      for edge <- ["top", "bottom"] do
        assert has_element?(
                 view,
                 "#reader-#{edge} .atlas-tab[title='Travel journals'] .hero-book-open"
               )
      end

      view |> element("#reader-bottom [data-step=next]") |> render_click()
      assert_patch(view, "/atlas/DE?q=ger&page=journals")
      assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Travel journals']")
      assert has_element?(view, "#reader-bottom button[disabled][aria-label='Next page']")

      assert has_element?(
               view,
               ".atlas-journal.landmark-solo .journal-cover img[src*='painted-train']"
             )

      assert has_element?(view, ".atlas-journal h2", "Two capitals")
      assert has_element?(view, ".atlas-journal-places", ~r/^Berlin$/)
      assert has_element?(view, "a.atlas-journal[href='/journals/#{trip.slug}']:not([target])")
      view |> element("#reader-top [data-step=prev]") |> render_click()
      assert_patch(view, "/atlas/DE?q=ger&page=arrival")

      {:ok, view, _} = live(conn, ~p"/atlas/FR")
      view |> element("#reader-top .atlas-tab[title='Travel journals']") |> render_click()
      assert has_element?(view, ".atlas-journal-places", ~r/^Paris$/)
      assert has_element?(view, "a.atlas-journal[href='/journals/#{trip.slug}']")
    end

    test "journals exclude other travellers and unfinished trips and include joined trips", %{
      conn: conn
    } do
      user = user_fixture()
      friend = user_fixture()
      Social.add_friends(user.id, friend.id)
      conn = log_in_user(conn, user)
      berlin = Geo.find_city_by_geonames_id("2950159")
      shared = trip_fixture(friend, %{name: "Guest", status: Trip.finished()})

      for trip <- [shared, trip_fixture(user, %{}), trip_fixture(user, %{status: Trip.draft()})] do
        {:ok, _} =
          Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 1})
      end

      {:ok, view, _} = live(conn, ~p"/atlas/DE?page=journals")
      assert has_element?(view, "#atlas-reader[data-page=overview]")
      refute has_element?(view, ".atlas-tab[title='Travel journals']")
      {:ok, _} = Planning.add_trip_participant(shared, friend, user.id)
      {:ok, view, _} = live(conn, ~p"/atlas/DE?page=journals")
      assert has_element?(view, ".atlas-journal.landmark-solo", "Guest")
    end

    test "journal spreads continue newest first and preserve shelf numbers", %{conn: conn} do
      user = user_fixture()
      berlin = Geo.find_city_by_geonames_id("2950159")

      for year <- 2021..2024 do
        date = Date.new!(year, 6, 12)

        trip =
          trip_fixture(user, %{
            name: "Summer #{year}",
            status: Trip.finished(),
            start_date: date,
            end_date: date
          })

        if year != 2022 do
          {:ok, _} =
            Planning.create_destination(trip, %{city_id: berlin.id, start_day: 0, end_day: 0})
        end
      end

      {:ok, view, _} = live(log_in_user(conn, user), ~p"/atlas/DE?page=journals")
      assert has_element?(view, ".atlas-journal:first-of-type .journal-cover", "Vol. 4")
      assert has_element?(view, ".atlas-journal + .atlas-journal", "Summer 2023")
      view |> element("#reader-top [data-step=next]") |> render_click()
      assert_patch(view, "/atlas/DE?page=journals-2")
      assert has_element?(view, ".atlas-journal.landmark-solo", "Summer 2021")

      assert has_element?(
               view,
               "#reader-bottom .atlas-tab[aria-current][title='Travel journals']"
             )

      assert has_element?(view, "#reader-top button[disabled][aria-label='Next page']")
    end

    test "bookmarks preserve the search and show both passports on arrival", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas/JP?q=jap&page=invalid")

      assert has_element?(view, "#reader-top button[disabled][aria-label='Previous page']")
      book = view |> render() |> Floki.parse_document!()

      for edge <- ["top", "bottom"] do
        assert Floki.attribute(book, "#reader-#{edge} .atlas-tab", "title") ==
                 ~w(Overview Soul Discovery Essentials)

        assert has_element?(view, "#reader-#{edge} .atlas-tab[title='Overview'] .hero-globe-alt")
        assert has_element?(view, "#reader-#{edge} .atlas-tab[title='Soul'] .hero-heart")
        assert has_element?(view, "#reader-#{edge} .atlas-tab[title='Discovery'] .hero-map")
        assert has_element?(view, "#reader-#{edge} .atlas-tab[title='Essentials'] svg")
      end

      assert has_element?(view, "#reader-bottom .atlas-tab[aria-current][aria-label='Overview']")
      view |> element("#reader-top [data-step=next]") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=soul")
      assert has_element?(view, ".soul-essay h1")
      view |> element("#reader-top .atlas-tab[title='Discovery']") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=discovery")
      view |> element("#reader-bottom .atlas-tab[aria-label='Essentials']") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=planning")
      assert has_element?(view, "#reader-top .atlas-tab[aria-current][aria-label='Essentials']")
      assert has_element?(view, "#atlas-power", "100 V")
      assert has_element?(view, "#atlas-power figcaption", "Type A")
      assert has_element?(view, "#atlas-power figcaption", "Type B")
      assert length(Floki.find(Floki.parse_document!(render(view)), "#atlas-power svg")) == 2
      assert has_element?(view, "#atlas-seasons dd", "Mar–May")
      assert has_element?(view, "#atlas-seasons dd", "Sep–Nov")
      assert has_element?(view, "#atlas-seasons a[href='https://www.japan.travel/en/gc/tips/']")

      assert length(Floki.find(Floki.parse_document!(render(view)), ".atlas-weather tbody tr")) ==
               12

      view |> element("#reader-bottom [data-step=next]") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=arrival")
      refute has_element?(view, "#atlas-seasons")

      assert has_element?(
               view,
               "#atlas-advice a[href='https://travel.gc.ca/destinations/japan#risk']"
             )

      assert has_element?(view, "#atlas-emergency", "119")
      assert has_element?(view, "#reader-bottom button[disabled][aria-label='Next page']")
      assert has_element?(view, "#atlas-visa-RU", "Russian passport")
      assert has_element?(view, "#atlas-visa-DE", "German passport")
      assert has_element?(view, "#atlas-visa-RU a[href='/atlas/RU']:not([target])")
      assert has_element?(view, "#atlas-visa-DE a[href='/atlas/DE']:not([target])")
      assert has_element?(view, "#atlas-visa-RU a[href$='russia.html']")
      assert has_element?(view, "#atlas-visa-DE a[href$='novisa.html']")
      view |> element("#reader-bottom .atlas-tab[aria-label='Overview']") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap")
      assert has_element?(view, ".atlas-navigation a[href='/atlas?q=jap#book-JP']")
      view |> element("#reader-top .atlas-tab[aria-label='Essentials']") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=planning")
      view |> element("#reader-top [data-step=prev]") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=landmarks-5")
    end

    test "guidance without a station appears alongside entry requirements", %{conn: conn} do
      conn = log_in_user(conn, user_fixture(%{locale: "ru"}))
      {:ok, view, _} = live(conn, ~p"/atlas/VN?page=arrival")
      assert has_element?(view, "#atlas-seasons dt", "Поездки по стране")
      assert has_element?(view, "#atlas-seasons dd", "мар–май")
      refute has_element?(view, ".atlas-weather")
    end

    test "weather alone does not generate a travel season" do
      html =
        render_component(&Reader.planning/1,
          book: %{title: "Austria", country: %{iso: "AT"}},
          essentials: %{Geo.travel_essentials("AT") | seasons: nil},
          display_currency: "EUR"
        )

      assert html =~ "Monthly weather"
      assert html =~ "atlas-weather"
      refute html =~ "atlas-seasons"
    end

    test "the opening spread shows both pages of the English essay without illustrations", %{
      conn: conn
    } do
      conn = log_in_user(conn, user_fixture(%{locale: "en"}))
      stories = "priv/atlas/soul.json" |> File.read!() |> Jason.decode!()

      for {iso, story} <- stories do
        {:ok, view, _} = live(conn, ~p"/atlas/#{iso}?page=soul")
        assert has_element?(view, ".soul-essay h1", story["en"]["title"])
        refute has_element?(view, "#atlas-guide img")

        assert view
               |> render()
               |> Floki.parse_document!()
               |> Floki.find(".soul-essay p")
               |> Enum.map(&Floki.text/1) ==
                 story["en"]["story"] ++ story["en"]["visit"]
      end
    end

    test "every atlas book has a Soul section with food and distinct illustrations" do
      guides = "priv/atlas/discovery.json" |> File.read!() |> Jason.decode!()
      stories = "priv/atlas/soul.json" |> File.read!() |> Jason.decode!()
      assert MapSet.new(Map.keys(stories)) == MapSet.new(Map.keys(guides))

      for {iso, story} <- stories do
        assert Enum.any?(story["symbols"], &(&1["en"]["category"] == "Food")),
               "Missing local food in #{iso}"
      end

      art = for {_, story} <- stories, symbol <- story["symbols"], do: symbol["art"]
      assert Enum.uniq(art) == art
    end

    test "the Soul bookmark opens a localised essay and sourced symbol spreads", %{conn: conn} do
      stories = "priv/atlas/soul.json" |> File.read!() |> Jason.decode!()
      conn = log_in_user(conn, user_fixture(%{locale: "ru"}))

      for {iso, story} <- stories do
        {:ok, view, _} = live(conn, ~p"/atlas/#{iso}")
        view |> element("#reader-bottom .atlas-tab[title='Душа страны']") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=soul")
        assert has_element?(view, ".soul-essay h1", story["ru"]["title"])
        refute has_element?(view, "#atlas-guide img")
        assert [_ | _] = story["symbols"]
        assert [_ | _] = story["sources"]
        assert Enum.all?(story["sources"], &String.starts_with?(&1, "https://"))

        for {side, index} <- Enum.with_index(~w(story visit), 1) do
          for locale <- ~w(en ru) do
            assert String.trim(story[locale]["title"]) != ""
            assert [_ | _] = story[locale][side]
            assert Enum.all?(story[locale][side], &(String.trim(&1) != ""))
          end

          for paragraph <- story["ru"][side] do
            assert has_element?(view, ".soul-essay > div:nth-child(#{index}) p", paragraph)
          end
        end

        for {pair, n} <- story["symbols"] |> Enum.chunk_every(2) |> Enum.with_index(1) do
          view |> element("#reader-top [data-step=next]") |> render_click()
          assert_patch(view, "/atlas/#{iso}?page=symbols-#{n}")
          assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Душа страны']")
          assert has_element?(view, ".landmark-solo") == (length(pair) == 1)

          for symbol <- pair do
            for locale <- ~w(en ru), field <- ~w(title category note) do
              assert String.trim(symbol[locale][field]) != ""
            end

            path = "/images/atlas/soul/#{symbol["art"]}.svg"
            assert File.exists?("priv/static" <> path)
            assert has_element?(view, ".landmark-art img[src='#{path}']")
            assert has_element?(view, ".landmark-note", symbol["ru"]["note"])
            assert "https://" <> _ = symbol["source"]

            assert has_element?(
                     view,
                     "footer a[target='_blank'][href='#{symbol["source"]}']",
                     symbol["publisher"]
                   )
          end
        end

        view |> element("#reader-top [data-step=next]") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=discovery")
        view |> element("#reader-top .atlas-tab[title='Душа страны']") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=soul")
        view |> element("#reader-top [data-step=prev]") |> render_click()
        assert_patch(view, "/atlas/#{iso}")
      end
    end

    test "illustrated guides open Discovery and return to the preceding section", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      stories = "priv/atlas/soul.json" |> File.read!() |> Jason.decode!()

      for iso <- File.read!("priv/atlas/discovery.json") |> Jason.decode!() |> Map.keys() do
        {:ok, view, _} = live(conn, ~p"/atlas/#{iso}")
        assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Overview']")

        view |> element("#reader-bottom .atlas-tab[title='Discovery']") |> render_click()

        assert_patch(view, "/atlas/#{iso}?page=discovery")
        assert has_element?(view, "#reader-bottom .atlas-tab[aria-current][title='Discovery']")
        assert has_element?(view, "#reader-top a[data-step=next][href$='page=landmarks-1']")

        if iso in ~w(BQ EH TK) do
          refute has_element?(view, ".discovery-plate .plate-capital")
          assert has_element?(view, ".discovery-plate .plate-city[target='_blank']")

          if iso == "BQ" do
            assert has_element?(
                     view,
                     ".discovery-plate .plate-city[target='_blank']",
                     "Kralendijk"
                   )

            assert has_element?(view, ".discovery-plate", "Sint Eustatius")
            assert has_element?(view, ".discovery-plate", "Saba")
          end
        else
          assert has_element?(view, ".discovery-plate .plate-capital[target='_blank']")
        end

        refute has_element?(view, ".discovery-key", "Water")
        map = view |> render() |> Floki.parse_document!()
        highlights = Floki.attribute(map, ".discovery-plate .plate-highlight", "data-sight")
        assert highlights != []
        assert Enum.uniq(highlights) == highlights
        if iso in ~w(JP AT IS), do: assert(length(highlights) == 6)
        assert highlights == Floki.attribute(map, ".discovery-index [data-sight]", "data-sight")

        for id <- highlights do
          assert has_element?(view, ".plate-highlight image[href$='/#{id}.svg']")
          assert has_element?(view, "#sight-#{id} a[target='_blank']", "Visitor guide")
          assert has_element?(view, "#sight-#{id} a[href^='https://www.google.com/maps/']")
        end

        for {kind, title} <- [{"park", "National park"}, {"peak", "Peak"}] do
          assert has_element?(view, ".discovery-key span", title) ==
                   has_element?(view, ".discovery-plate .plate-#{kind}")
        end

        for ext <- ~w(webp svg) do
          path = "/images/atlas/discovery/#{String.downcase(iso)}.#{ext}"
          assert has_element?(view, ".discovery-plate image[href='#{path}']")
          assert File.exists?(Application.app_dir(:hamster_travel, "priv/static" <> path))
        end

        view |> element("#reader-top [data-step=prev]") |> render_click()

        last_spread = div(length(stories[iso]["symbols"]) + 1, 2)
        assert_patch(view, "/atlas/#{iso}?page=symbols-#{last_spread}")

        view |> element("#reader-top .atlas-tab[aria-label='Discovery']") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=discovery")
      end
    end

    test "discovery turns through each country's landmark spreads", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())

      for {iso, count} <- [
            {"JP", 10},
            {"AT", 7},
            {"IS", 8},
            {"AD", 2},
            {"AE", 5},
            {"AR", 8},
            {"AU", 8},
            {"BA", 5},
            {"BQ", 5},
            {"BR", 10},
            {"CH", 7}
          ] do
        {:ok, view, _} = live(conn, ~p"/atlas/#{iso}?page=discovery")

        images =
          for n <- 1..div(count + 1, 2), reduce: [] do
            images ->
              html = view |> element("#reader-bottom [data-step=next]") |> render_click()
              assert_patch(view, "/atlas/#{iso}?page=landmarks-#{n}")
              assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Discovery']")
              assert has_element?(view, ".landmark-solo") == n * 2 > count
              sights = html |> Floki.parse_document!() |> Floki.find(".atlas-landmark")
              assert length(sights) == min(2, count - (n - 1) * 2)
              images ++ Enum.map(sights, &check_landmark/1)
          end

        assert length(Enum.uniq(images)) == count
        view |> element("#reader-top [data-step=next]") |> render_click()
        assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Essentials']")
        view |> element("#reader-bottom [data-step=prev]") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=landmarks-#{div(count + 1, 2)}")
        view |> element("#reader-bottom .atlas-tab[title='Discovery']") |> render_click()
        assert_patch(view, "/atlas/#{iso}?page=discovery")
      end
    end

    test "every landmark has an illustration, a Maps query, a source and copy in both languages" do
      atlas = Application.app_dir(:hamster_travel, "priv/atlas")
      books = atlas |> Path.join("landmarks.json") |> File.read!() |> Jason.decode!()
      notes = atlas |> Path.join("sights.json") |> File.read!() |> Jason.decode!()

      maps = atlas |> Path.join("discovery.json") |> File.read!() |> Jason.decode!()
      assert Enum.sort(Map.keys(books)) == Enum.sort(Geo.list_country_iso_codes())
      assert Enum.sort(Map.keys(books)) == Enum.sort(Map.keys(maps))

      for {iso, entries} <- books do
        assert entries != [], "Empty landmark list for #{iso}"
        assert Enum.uniq_by(entries, & &1["art"]) == entries

        points = Map.fetch!(maps, iso)
        capitals = Map.get(%{"BQ" => 0, "EH" => 0, "TK" => 0, "ZA" => 3}, iso, 1)
        assert Enum.count(points, &(&1["kind"] == "capital")) == capitals
        highlights = for point <- points, point["art"], do: point["art"]
        assert highlights != []
        assert Enum.uniq(highlights) == highlights

        if iso not in ~w(JP AT IS) do
          assert Enum.sort(highlights) == Enum.sort(Enum.map(entries, & &1["art"]))
        end

        for %{"art" => art, "query" => query} = entry <- entries do
          note = Map.fetch!(notes, art)
          assert String.trim(query) != ""
          assert String.starts_with?(note["source"], "https://")

          assert File.exists?(
                   Application.app_dir(
                     :hamster_travel,
                     "priv/static/images/atlas/discovery/sights/#{art}.svg"
                   )
                 )

          for locale <- ~w(en ru),
              text <- [entry[locale]["title"], entry[locale]["location"], note[locale]] do
            assert is_binary(text) and String.trim(text) != "",
                   "Missing #{locale} copy for #{iso}/#{art}"
          end
        end
      end
    end

    test "landmark links preserve filters and reject pages outside the book", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/JP?q=jap&page=landmarks-1")
      assert has_element?(view, ".atlas-landmark h2", "Mount Fuji")
      assert has_element?(view, ".atlas-landmark h2", "Fushimi Inari Taisha")
      view |> element("#reader-top [data-step=prev]") |> render_click()
      assert_patch(view, "/atlas/JP?q=jap&page=discovery")

      {:ok, view, _} = live(conn, ~p"/atlas/JP?page=landmarks-6")
      assert has_element?(view, ".atlas-frontispiece")
    end

    test "an unknown section falls back to the overview", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas/JP?page=missing")
      assert has_element?(view, "#reader-top .atlas-tab[aria-current][title='Overview']")
    end

    test "guides without station data skip the climate page", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas/VA")
      view |> element("#reader-bottom .atlas-tab[aria-label='Essentials']") |> render_click()
      assert_patch(view, "/atlas/VA?page=arrival")
      refute has_element?(view, ".atlas-weather")
      assert has_element?(view, "#atlas-advice a")
      assert has_element?(view, "#reader-top .atlas-folio", "8 / 8")
      assert has_element?(view, "#reader-top button[disabled][aria-label='Next page']")
      view |> element("#reader-bottom [data-step=prev]") |> render_click()
      assert_patch(view, "/atlas/VA?page=landmarks-2")
    end

    test "shows the role of each city in the guide", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())

      for {iso, rows} <- [
            {"GS", [{"Administrative center", "King Edward Point"}]},
            {"EH", [{"Main city", "Laayoune"}]},
            {"PS",
             [{"Declared capital", "East Jerusalem"}, {"Administrative center", "Ramallah"}]},
            {"LK",
             [
               {"Administrative capital", "Sri Jayewardenepura Kotte"},
               {"Commercial capital", "Colombo"}
             ]}
          ] do
        {:ok, view, _} = live(conn, ~p"/atlas/#{iso}")

        for {{label, name}, index} <- Enum.with_index(rows, 1) do
          assert has_element?(view, ".atlas-seat:nth-child(#{index}) dt", label)
          assert has_element?(view, ".atlas-seat:nth-child(#{index}) dd a", name)
        end
      end
    end

    test "lists multiple capitals and omits the row when none are recorded", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/ZA")
      assert has_element?(view, "#atlas-capital dt", "Capitals")

      for city <- ["Pretoria", "Cape Town", "Bloemfontein"] do
        assert_capital_link(view, city, "South Africa")
      end

      {:ok, view, _} = live(conn, ~p"/atlas/TK")
      refute has_element?(view, "#atlas-capital")
    end

    test "shows ranges for consecutive hourly offsets and preserves fractional offsets", %{
      conn: conn
    } do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/RU")
      assert has_element?(view, "#atlas-time-zones dd", "UTC+2 to UTC+12")
      {:ok, view, _} = live(conn, ~p"/atlas/AU")
      assert has_element?(view, "#atlas-time-zones dd", "UTC+8:45")
      refute has_element?(view, "#atlas-time-zones small")
      refute has_element?(view, ".atlas-local-name")
    end

    test "shows how far ahead or behind the saved home city a country is", %{conn: conn} do
      berlin = Geo.find_city_by_geonames_id("2950159")
      conn = log_in_user(conn, user_fixture(%{home_city_id: berlin.id}))
      {:ok, view, _} = live(conn, ~p"/atlas/NP")
      assert has_element?(view, "#atlas-time-zones dd", "UTC+5:45")
      assert has_element?(view, "#atlas-time-zones small", ~r/^Berlin \+[34]:45$/)

      {:ok, view, _} = live(conn, ~p"/atlas/IS")
      assert has_element?(view, "#atlas-time-zones small", ~r/^Berlin −[12] h$/)

      {:ok, view, _} = live(conn, ~p"/atlas/DE")
      assert has_element?(view, "#atlas-time-zones small", "Berlin ±0 h")

      {:ok, view, _} = live(conn, ~p"/atlas/RU")

      assert has_element?(
               view,
               "#atlas-time-zones small",
               ~r/^Berlin (?:\+1…\+11|±0…\+10) h$/
             )
    end

    test "uses the localized home city name", %{conn: conn} do
      berlin = Geo.find_city_by_geonames_id("2950159")
      conn = log_in_user(conn, user_fixture(%{home_city_id: berlin.id, locale: "ru"}))
      {:ok, view, _} = live(conn, ~p"/atlas/DE")
      assert has_element?(view, "#atlas-time-zones small", "Берлин ±0 ч")
    end

    test "returns to the atlas for an unknown country", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/atlas"}}} =
               live(log_in_user(conn, user_fixture()), ~p"/atlas/ZZ")
    end
  end

  defp assert_capital_link(view, city, country) do
    query = URI.encode_www_form("#{city}, #{country}")
    url = "https://www.google.com/maps/search/?api=1&query=#{query}"
    assert has_element?(view, "#atlas-capital a[href='#{url}'][target='_blank']", city)
  end

  defp add_destinations(trip, codes, first_day \\ 0) do
    for {iso, day} <- Enum.with_index(codes, first_day) do
      country = country_fixture(%{iso: iso})
      region = region_fixture(country, %{geonames_id: "region-#{iso}"})
      city = city_fixture(country, region, %{geonames_id: "city-#{iso}"})

      {:ok, _} =
        Planning.create_destination(trip, %{city_id: city.id, start_day: day, end_day: day})
    end
  end

  defp featured_codes(conn) do
    {:ok, _, html} = live(conn, ~p"/atlas")

    html
    |> Floki.parse_document!()
    |> Floki.attribute("#atlas-featured a", "id")
    |> Enum.map(&String.replace_prefix(&1, "featured-", ""))
  end

  defp check_landmark(sight) do
    assert Floki.text(Floki.find(sight, "h2")) != ""
    assert Floki.text(Floki.find(sight, ".landmark-note")) != ""
    assert [image] = Floki.attribute(sight, "img", "src")
    assert File.exists?(Application.app_dir(:hamster_travel, "priv/static" <> image))

    assert [url, url, guide] =
             Floki.attribute(sight, "a[target='_blank'][rel='noopener noreferrer']", "href")

    assert %URI{host: "www.google.com", path: "/maps/search/", query: query} = URI.parse(url)
    assert %{"api" => "1", "query" => place} = URI.decode_query(query)
    assert place != ""
    assert String.starts_with?(guide, "https://")
    image
  end
end
