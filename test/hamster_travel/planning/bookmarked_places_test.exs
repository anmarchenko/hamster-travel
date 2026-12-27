defmodule HamsterTravel.Planning.BookmarkedPlacesTest do
  use HamsterTravel.DataCase
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Planning, Repo}
  alias HamsterTravel.Planning.Location

  setup do
    user = user_fixture()
    %{user: user, trip: trip_fixture(user, %{})}
  end

  test "bookmarks have optional locations and remain separate from activities and routes", ctx do
    before = Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{})

    {:ok, bookmark} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{
        name: "Market",
        description: "Daily 08:00–20:00. Pick up picnic supplies.",
        location: %{address: "Market street", lat: 52.51, lon: 13.42, location_source: :manual}
      })

    assert bookmark.location.address == "Market street"

    for scope <- ~w(all city day), day <- ~w(1 2 3) do
      map =
        Planning.activity_map(Planning.get_trip!(ctx.trip.id), %{"scope" => scope, "day" => day})

      assert [%{kind: "bookmark", entity_id: id}] = map.pins
      assert id == bookmark.id
      assert map.activities == []
      assert map.legs == before.legs
    end

    assert Planning.list_activities(ctx.trip) == []

    {:ok, freeform} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{name: "Somewhere to eat"})

    assert freeform.location == nil
    assert length(Planning.list_bookmarked_places(ctx.trip)) == 2
  end

  test "editing preserves the point until the address is changed, and deleting cleans its location",
       ctx do
    {:ok, place} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{
        name: "Cafe",
        location: %{address: "Old street", lat: 52.5, lon: 13.4, location_source: :manual}
      })

    {:ok, edited} =
      Planning.update_bookmarked_place(ctx.trip, ctx.user, place.id, %{
        name: "Favourite cafe",
        description: "Opens early. Try the pastries."
      })

    assert edited.location.lat == 52.5

    {:ok, moved} =
      Planning.update_bookmarked_place(ctx.trip, ctx.user, place.id, %{
        location: %{address: "New street"}
      })

    assert moved.location.address == "New street"
    assert moved.location.lat == nil
    assert moved.location.lon == nil
    assert {:ok, _} = Planning.delete_bookmarked_place(ctx.trip, ctx.user, place.id)
    assert Repo.get(Location, place.location.id) == nil
    assert Planning.list_bookmarked_places(ctx.trip) == []
  end

  test "bookmark writes require membership and scope records to their trip", ctx do
    outsider = user_fixture()
    other = trip_fixture(ctx.user, %{name: "Other trip"})

    assert {:error, :unauthorized} =
             Planning.create_bookmarked_place(ctx.trip, outsider, %{name: "No"})

    assert {:error, :unauthorized} =
             Planning.create_bookmarked_place(ctx.trip, nil, %{name: "No"})

    {:ok, place} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{name: "Cafe", trip_id: other.id})

    assert place.trip_id == ctx.trip.id

    assert {:error, :not_found} =
             Planning.update_bookmarked_place(other, ctx.user, place.id, %{name: "No"})

    assert {:error, :not_found} = Planning.delete_bookmarked_place(other, ctx.user, place.id)

    assert {:error, :unauthorized} =
             Planning.update_bookmarked_place(ctx.trip, outsider, place.id, %{name: "No"})

    assert {:error, :unauthorized} =
             Planning.delete_bookmarked_place(ctx.trip, outsider, place.id)

    assert {:error, changeset} =
             Planning.update_bookmarked_place(ctx.trip, ctx.user, place.id, %{name: ""})

    assert "can't be blank" in errors_on(changeset).name
  end

  test "map bookmarking is idempotent and only retains bookmark fields", ctx do
    place = %{
      "name" => "Cafe",
      "lat" => 52.5,
      "lon" => 13.4,
      "address" => "Cafe street",
      "provider_id" => "cafe-1",
      "bookmark_description" => "Mon 09:00–18:00",
      "description" => "Activity description",
      "link" => "https://cafe.example/",
      "day_index" => 2
    }

    assert {:ok, first} = Planning.bookmark_place_from_map(ctx.trip, ctx.user, place)
    assert {:ok, second} = Planning.bookmark_place_from_map(ctx.trip, ctx.user, place)
    assert first.id == second.id
    assert first.description == "Mon 09:00–18:00"
    assert first.location.location_provider_id == "cafe-1"
    assert length(Planning.list_bookmarked_places(ctx.trip)) == 1
    assert Planning.list_activities(ctx.trip) == []
    assert {:error, :invalid_place} = Planning.bookmark_place_from_map(ctx.trip, ctx.user, %{})
  end

  test "trip copies own independent bookmarked locations", ctx do
    {:ok, original} =
      Planning.create_bookmarked_place(ctx.trip, ctx.user, %{
        name: "Market",
        description: "Buy snacks.",
        location: %{address: "Market road"}
      })

    attrs =
      Map.take(ctx.trip, ~w(name dates_unknown start_date end_date currency status people_count)a)
      |> Map.put(:name, "Copy with bookmarks")

    {:ok, copy} = Planning.create_trip(attrs, ctx.user, ctx.trip)
    assert [copied] = Planning.list_bookmarked_places(copy)
    assert copied.id != original.id
    assert copied.location.id != original.location.id
    assert copied.location.address == original.location.address
    assert copied.description == original.description
  end
end
