defmodule HamsterTravelWeb.AtlasLiveTest do
  use HamsterTravelWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravel.Planning.Trip
  alias HamsterTravelWeb.AtlasLive.Cover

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
      assert Enum.sort(Enum.take(picks, 2)) == ["featured-DE", "featured-FR"]
      assert length(Enum.uniq(picks)) == 8

      {:ok, guide, _} = view |> element("#featured-DE") |> render_click() |> follow_redirect(conn)
      assert has_element?(guide, ".atlas-navigation a[href='/atlas#featured-DE']")
      {:ok, _, html} = live(conn, ~p"/atlas")
      assert Floki.attribute(Floki.parse_document!(html), "#atlas-featured a", "id") == picks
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

      {:ok, guide, _} = view |> element("#book-DE") |> render_click() |> follow_redirect(conn)
      assert has_element?(guide, "#atlas-guide h1", "Germany")
      assert has_element?(guide, ".atlas-frontispiece img[src='/images/atlas/de.svg']")
      assert has_element?(guide, "#atlas-guide dd", "EUR")
      assert has_element?(guide, "#atlas-guide dd", "German")
      assert has_element?(guide, "#atlas-population small", "17th largest in the world")
      assert has_element?(guide, "#atlas-area dd", "357,021 km²")
      assert has_element?(guide, "#atlas-area small", "63rd largest in the world")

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
      assert has_element?(view, "#atlas-population small", "180/246 in the world")
      assert has_element?(view, "#atlas-area small", "108th largest in the world")

      assert has_element?(view, "#atlas-density small", "235/246 in the world")

      {:ok, view, _} = live(conn, ~p"/atlas/GQ")
      assert has_element?(view, "#atlas-area small", "146/246 in the world")

      {:ok, view, _} = live(conn, ~p"/atlas/VA")
      assert has_element?(view, "#atlas-area dd", "0.44 km²")
      assert has_element?(view, "#atlas-area small", "246/246 in the world")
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
      assert has_element?(view, "#atlas-driving dd", "Правостороннее")
      assert has_element?(view, "#atlas-capital dt", "Столица")
      assert has_element?(view, "#atlas-capital dd", "Берлин")
      assert has_element?(view, "#atlas-languages dt", "Официальный язык")
      assert has_element?(view, "#atlas-languages dd", ~r/^немецкий$/)
      assert has_element?(view, "#atlas-area dt", "Площадь")
      assert has_element?(view, "#atlas-area small", "63-е место в мире")
      assert has_element?(view, ".atlas-page img[alt='Флаг (Германия)']")
      assert has_element?(view, ".atlas-navigation", "Атлас мира")

      {:ok, view, _} = live(conn, ~p"/atlas/IS")
      assert has_element?(view, "#atlas-population small", "180/246 в мире")
    end

    test "shows the flag above the facts and links to the next guide", %{conn: conn} do
      {:ok, view, _} = live(log_in_user(conn, user_fixture()), ~p"/atlas/JP")
      assert has_element?(view, ".atlas-continent", "Eastern Asia")
      assert has_element?(view, ".atlas-local-name", "日本")
      assert has_element?(view, "#atlas-density dd", "335 people/km²")
      assert has_element?(view, "#atlas-density small", "40th most densely populated")
      assert has_element?(view, "#atlas-time-zones dd", "UTC+9")
      assert has_element?(view, "#atlas-driving dd", "Left")
      assert has_element?(view, ".atlas-codes dd", "+81")
      assert has_element?(view, ".atlas-codes dd", ".jp")
      assert has_element?(view, "#atlas-capital dt", "Capital")
      assert has_element?(view, "#atlas-capital dd", "Tokyo")
      assert has_element?(view, "#atlas-guide dd", "JPY")
      assert has_element?(view, ".atlas-page img[src='https://flagcdn.com/jp.svg'] + dl")
      assert has_element?(view, ".atlas-navigation a[href='/atlas/JO']")
      assert has_element?(view, ".atlas-navigation a[href='/atlas#book-JP']")
    end

    test "lists multiple capitals and omits the row when none are recorded", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      {:ok, view, _} = live(conn, ~p"/atlas/ZA")
      assert has_element?(view, "#atlas-capital dt", "Capitals")

      for city <- ["Pretoria", "Cape Town", "Bloemfontein"] do
        assert has_element?(view, "#atlas-capital dd", city)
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
      refute has_element?(view, ".atlas-local-name")
    end

    test "returns to the atlas for an unknown country", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/atlas"}}} =
               live(log_in_user(conn, user_fixture()), ~p"/atlas/ZZ")
    end
  end
end
