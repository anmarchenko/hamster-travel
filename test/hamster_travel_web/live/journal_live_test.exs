defmodule HamsterTravelWeb.JournalLiveTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Mcp, Planning, Repo, Social}
  alias HamsterTravel.Planning.{Trip, TripTombstone}

  setup %{conn: conn} do
    user = user_fixture()
    trip = trip_fixture(user, %{name: "Along the coast", status: Trip.finished()})
    %{conn: log_in_user(conn, user), user: user, trip: trip}
  end

  test "Trips and the finished trip both open the journal", %{conn: conn, trip: trip, user: user} do
    trip_fixture(user, %{name: "Still planning"})
    trip_fixture(%{name: "Another traveller", status: Trip.finished()})
    {:ok, plans, _} = live(conn, ~p"/plans")
    assert has_element?(plans, "#travel-journals[href='/journals']")
    {:ok, shelf, _} = live(conn, ~p"/journals")
    assert has_element?(shelf, "#journal-shelf a[href='/journals/#{trip.slug}']", trip.name)
    refute has_element?(shelf, "#journal-shelf a:nth-child(2)")
    {:ok, detail, _} = live(conn, ~p"/trips/#{trip.slug}")
    assert has_element?(detail, "a[href='/journals/#{trip.slug}']")
    {:ok, view, _} = live(conn, ~p"/journals/#{trip.slug}?page=bad")
    assert has_element?(view, "#journal-reader[data-page=route]")
    view |> element("[data-step=next]") |> render_click()
    assert_patch(view, ~p"/journals/#{trip.slug}?page=day-1")
    refute has_element?(view, ".journal-print")
  end

  test "personal entries survive reload and stay private on a shared trip", %{
    conn: conn,
    user: user,
    trip: trip
  } do
    friend = user_fixture()
    Social.add_friends(user.id, friend.id)
    assert [] == Planning.list_journals(friend)
    assert_raise Ecto.NoResultsError, fn -> Planning.fetch_journal!(friend, trip.slug) end
    assert :error = Planning.write_journal_entry(friend, trip.id, 0, "Outside")
    {:ok, _} = Planning.add_trip_participant(trip, user, friend.id)
    {:ok, view, _} = live(conn, ~p"/journals/#{trip.slug}?page=day-2")
    view |> element("#journal-write") |> render_click()
    view |> form("#journal-form", body: "A quiet morning") |> render_submit()
    assert has_element?(view, ".journal-memory", "A quiet morning")
    assert :ok = Planning.write_journal_entry(friend, trip.id, 1, "Other notebook")
    assert :error = Planning.write_journal_entry(user, trip.id, trip.duration, "Invalid")
    assert :error = Planning.write_journal_entry(user, trip.id, 0, String.duplicate("x", 2001))
    {:ok, fresh, _} = live(conn, ~p"/journals/#{trip.slug}?page=day-2")
    assert has_element?(fresh, ".journal-memory", "A quiet morning")
    refute render(fresh) =~ "Other notebook"
    assert :ok = Planning.write_journal_entry(user, trip.id, 1, "Revised")
    assert {_, %{1 => "Revised"}} = Planning.fetch_journal!(user, trip.slug)
    assert :ok = Planning.write_journal_entry(user, trip.id, 1, "")
    assert {_, entries} = Planning.fetch_journal!(user, trip.slug)
    assert entries == %{}
    assert {_, %{1 => "Other notebook"}} = Planning.fetch_journal!(friend, trip.slug)
  end

  test "restoring a trip recovers its entries", %{trip: trip, user: user} do
    assert :ok = Planning.write_journal_entry(user, trip.id, 0, "By the lake")
    document = %{"title" => %{"en" => "By the lake"}}
    Repo.insert!(%Planning.Journal{trip_id: trip.id, document: document})
    assert {:ok, _} = Planning.delete_trip(trip)
    tombstone = Repo.get_by!(TripTombstone, original_slug: trip.slug)
    assert {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)

    assert {%{journal: %{document: ^document}}, %{0 => "By the lake"}} =
             Planning.fetch_journal!(user, restored.slug)
  end

  test "photos added later form spreads after the correct day and open in the trip gallery", %{
    conn: conn,
    trip: trip
  } do
    activity = activity_fixture(%{trip_id: trip.id, day_index: 1})
    {:ok, view, _} = live(conn, ~p"/journals/#{trip.slug}?page=day-2")
    refute has_element?(view, "option[value=photos-2-1]")

    for _ <- 1..3 do
      Repo.insert!(%Planning.Photo{
        trip_id: trip.id,
        activity_id: activity.id,
        storage_key: Ecto.UUID.generate(),
        file: %{file_name: "test.jpg", updated_at: nil}
      })
    end

    send(view.pid, {[:photo, :created], %{}})
    assert has_element?(view, "option[value=photos-2-2]")
    view |> element("[data-step=next]") |> render_click()
    assert has_element?(view, ".journal-print + .journal-print")
    view |> element(".journal-print:first-child button") |> render_click()
    assert has_element?(view, "#trip-photo-gallery[data-open=true]")
  end

  test "editing a spread over MCP updates an open reader in place", %{
    conn: conn,
    trip: trip,
    user: user
  } do
    {:ok, view, _} = live(conn, ~p"/journals/#{trip.slug}?page=day-2")
    scopes = ~w(travel:read travel:write)

    assert {:ok, %{revision: rev}} =
             Mcp.call(user, scopes, "get_journal", %{"trip_id" => trip.id})

    assert {:ok, _} =
             Mcp.call(user, scopes, "save_journal", %{
               "trip_id" => trip.id,
               "expected_revision" => rev,
               "request_id" => Ecto.UUID.generate(),
               "changes" => %{"days" => [%{"day_index" => 1, "title" => %{"en" => "By canoe"}}]}
             })

    assert has_element?(view, "#journal-reader[data-page=day-2] h1", "By canoe")
  end

  test "the Seychelles edition keeps the route, activity excerpt and discoveries",
       %{conn: conn, user: user} do
    {trip, art} = seychelles(user)

    {:ok, _} =
      Planning.create_activity(trip, %{
        name: "Bicycle ride",
        day_index: 2,
        priority: 2,
        description: "<p>We rented bikes.</p>"
      })

    {:ok, view, html} = live(conn, ~p"/journals/#{trip.slug}")
    assert length(Floki.find(Floki.parse_document!(html), "#journal-contents option")) == 16
    assert has_element?(view, "svg.journal-map image")
    assert has_element?(view, ".journal-stops li:first-child", "18 October")
    assert has_element?(view, ".journal-stops li:last-child", "24 October")
    render_patch(view, ~p"/journals/#{trip.slug}?page=day-3")
    assert has_element?(view, "img[src*='#{art["shore"]}']")
    assert has_element?(view, ".journal-quote", "We rented bikes.")
    refute has_element?(view, ".journal-kicker", "From the trip plan")
    render_patch(view, ~p"/journals/#{trip.slug}?page=coco")
    assert has_element?(view, ".journal-naturalist", "Lodoicea maldivica")
  end

  test "repeated snorkelling days have different studies and keep their art with a memory",
       %{conn: conn, user: user} do
    {trip, art} = seychelles(user)
    :ok = Planning.write_journal_entry(user, trip.id, 9, "At the reef")
    {:ok, view, _} = live(conn, ~p"/journals/#{trip.slug}?page=day-8")

    for {day, scene, study} <- [
          {8, "snorkel", "fish"},
          {9, "crab", "mangrove"},
          {10, "shoal", "reef"}
        ] do
      render_patch(view, ~p"/journals/#{trip.slug}?page=#{"day-#{day}"}")
      assert has_element?(view, ".journal-scene[src*='#{art[scene]}']")
      assert has_element?(view, ".island-study[src*='#{art[study]}']")
    end

    assert has_element?(view, ".journal-memory", "At the reef")
    assert has_element?(view, ".journal-specimen a[href^='https://coralreef.noaa.gov/']")
  end

  defp seychelles(user) do
    trip =
      trip_fixture(user, %{
        name: "Seychelles",
        status: Trip.finished(),
        start_date: ~D[2026-10-17],
        end_date: ~D[2026-10-30]
      })

    data = Jason.decode!(File.read!("priv/repo/seychelles.json"))
    assert :ok = Mcp.Schema.validate(data["document"], Mcp.JournalSchema.changes())
    Mcp.Journals.validate!(data["document"], data["illustrations"], trip.duration)

    Repo.insert!(%Planning.Journal{
      trip_id: trip.id,
      document: data["document"],
      illustrations: data["illustrations"]
    })

    {trip, data["illustrations"]}
  end
end
