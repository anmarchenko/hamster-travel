defmodule HamsterTravel.Mcp.BookmarkedPlacesTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Mcp, Planning, Repo}
  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning.Location

  @scopes ~w(travel:read travel:write)

  setup do
    user = user_fixture()
    trip = trip_fixture(user, %{}) |> then(&Planning.get_trip!(&1.id))
    %{user: user, trip: trip, revision: Records.revision(trip)}
  end

  defp call(user, name, args), do: Mcp.call(user, @scopes, name, args)
  defp item(data), do: %{"type" => "bookmarked_place", "ref" => "saved-place", "data" => data}

  defp write_bookmarks(ctx, items, extra \\ %{}) do
    call(
      ctx.user,
      "update_trip",
      Map.merge(
        %{
          "request_id" => Ecto.UUID.generate(),
          "trip_id" => ctx.trip.id,
          "expected_revision" => ctx.revision,
          "items" => items
        },
        extra
      )
    )
  end

  defp read(ctx, extra \\ %{}) do
    call(
      ctx.user,
      "get_trip",
      Map.merge(
        %{
          "trip_id" => ctx.trip.id,
          "sections" => ["bookmarked_places"],
          "detail" => "full"
        },
        extra
      )
    )
  end

  test "bookmarks can be created with trips and read by default without days or costs", ctx do
    description =
      "Open 09:00–18:00.\nWorth visiting for the collection. Source: https://example.com/"

    assert {:ok, created} =
             call(ctx.user, "create_trip", %{
               "request_id" => Ecto.UUID.generate(),
               "trip" => %{"name" => "Places to consider", "duration" => 3},
               "items" => [
                 item(%{
                   "name" => "Musée d’Orsay",
                   "description" => description,
                   "location" => %{
                     "address" => "1 Rue de la Légion d'Honneur, Paris",
                     "lat" => 48.86,
                     "lon" => 2.3266
                   }
                 })
               ]
             })

    trip = Planning.get_trip!(created.trip_id)
    assert [bookmark] = trip.bookmarked_places
    assert bookmark.description == description
    assert bookmark.location.lat == 48.86
    assert trip.activities == []
    assert Planning.activity_map(trip, %{}).legs == []

    assert {:ok, response} =
             call(ctx.user, "get_trip", %{"trip_id" => trip.id, "detail" => "full", "days" => [2]})

    assert [saved] = response.bookmarked_places.items
    assert saved.name == "Musée d’Orsay"
    assert saved.description == description
    assert saved.address =~ "Paris"
    assert saved.lat == 48.86
    refute Map.has_key?(saved, :day_index)
    refute Map.has_key?(saved, :cost)
    refute Map.has_key?(saved, :location_provider_id)
  end

  test "address-only and freeform bookmarks remain optional and paginate independently of days",
       ctx do
    assert {:ok, created} =
             write_bookmarks(ctx, [
               item(%{"name" => "A cafe"}),
               item(%{"name" => "Local market", "address" => "Ask our host"})
             ])

    assert {:ok, response} = read(ctx, %{"limit" => 1, "days" => [2]})
    assert response.bookmarked_places.total == 2
    assert response.bookmarked_places.next_offset == 1
    assert [%{name: "A cafe"}] = response.bookmarked_places.items
    assert {:ok, second} = read(ctx, %{"offset" => 1})

    assert [%{name: "Local market", address: "Ask our host"} = bookmark] =
             second.bookmarked_places.items

    refute Map.has_key?(bookmark, :lat)
    assert response.revision == created.revision
  end

  test "plain descriptions survive exact edits, appends, rename and location replacement", ctx do
    original = "Hours: 09:00–18:00\nA < B & C. Visit the old wing."

    assert {:ok, created} =
             write_bookmarks(ctx, [
               item(%{
                 "name" => "Museum",
                 "description" => original,
                 "location" => %{"lat" => 48.86, "lon" => 2.33, "address" => "Old street"}
               })
             ])

    [result] = created.results

    edit =
      item(%{"name" => "Museum garden"})
      |> Map.put("id", result.id)
      |> Map.put("text_edits", [
        %{"field" => "description", "find" => "old wing", "replace" => "garden"},
        %{"field" => "description", "find" => "", "replace" => "Bring a picnic."}
      ])

    assert {:ok, edited} = write_bookmarks(%{ctx | revision: created.revision}, [edit])
    assert {:ok, response} = read(ctx)
    assert [bookmark] = response.bookmarked_places.items

    assert bookmark.description ==
             "Hours: 09:00–18:00\nA < B & C. Visit the garden.\n\nBring a picnic."

    assert bookmark.lat == 48.86

    assert {:error, %{code: "text_edit_required"}} =
             write_bookmarks(%{ctx | revision: edited.revision}, [
               item(%{"description" => "Replacement"}) |> Map.put("id", result.id)
             ])

    assert {:ok, moved} =
             write_bookmarks(%{ctx | revision: edited.revision}, [
               item(%{"location" => %{"address" => "New street"}}) |> Map.put("id", result.id)
             ])

    saved = hd(Planning.get_trip!(ctx.trip.id).bookmarked_places)
    assert saved.location.address == "New street"
    assert saved.location.lat == nil

    assert {:ok, _} =
             write_bookmarks(%{ctx | revision: moved.revision}, [
               item(%{"location" => nil}) |> Map.put("id", result.id)
             ])

    assert hd(Planning.get_trip!(ctx.trip.id).bookmarked_places).location == nil
  end

  test "idempotency, dry-run, rollback and revision conflicts protect bookmarked places", ctx do
    assert {:ok, preview} =
             write_bookmarks(ctx, [item(%{"name" => "Preview"})], %{"dry_run" => true})

    assert preview.dry_run
    assert Planning.list_bookmarked_places(ctx.trip) == []

    args = %{
      "request_id" => "bookmark-retry",
      "trip_id" => ctx.trip.id,
      "expected_revision" => ctx.revision,
      "items" => [item(%{"name" => "Keep"})]
    }

    assert {:ok, first} = call(ctx.user, "update_trip", args)
    assert {:ok, replay} = call(ctx.user, "update_trip", args)
    assert replay["trip_id"] == first.trip_id
    assert length(Planning.list_bookmarked_places(ctx.trip)) == 1

    assert {:error, %{code: "revision_conflict"}} =
             write_bookmarks(ctx, [item(%{"name" => "Stale"})])

    assert {:error, %{code: "validation_error"}} =
             write_bookmarks(%{ctx | revision: first.revision}, [
               item(%{"name" => "Rolled back"}),
               item(%{"name" => ""})
             ])

    assert Enum.map(Planning.list_bookmarked_places(ctx.trip), & &1.name) == ["Keep"]
  end

  test "web bookmark changes invalidate the MCP revision and descriptions are omitted in summary",
       ctx do
    assert {:ok, bookmark} =
             Planning.create_bookmarked_place(ctx.trip, ctx.user, %{
               name: "Cafe",
               description: "Nice terrace."
             })

    assert {:error, %{code: "revision_conflict"}} =
             write_bookmarks(ctx, [item(%{"name" => "Stale"})])

    assert {:ok, response} = read(ctx, %{"detail" => "summary"})
    assert [%{id: id} = saved] = response.bookmarked_places.items
    assert id == bookmark.id
    refute Map.has_key?(saved, :description)
  end

  test "invalid location and activity-only fields are rejected", ctx do
    for data <- [
          %{"name" => "Bad", "day_index" => 0},
          %{"name" => "Bad", "cost" => %{"amount" => "5"}},
          %{"name" => "Bad", "link" => "https://example.com"},
          %{"name" => "Bad", "location" => %{"lat" => 12}},
          %{"name" => "Bad", "location" => %{"lat" => 91, "lon" => 2}},
          %{"name" => "Bad", "address" => "Street", "location" => %{"lat" => 1, "lon" => 2}}
        ] do
      assert {:error, %{code: "invalid_arguments"}} = write_bookmarks(ctx, [item(data)])
    end

    assert Planning.list_bookmarked_places(ctx.trip) == []
  end

  test "permissions, trip-scoped IDs and delete clean up owned locations", ctx do
    outsider = user_fixture()

    assert {:error, %{code: "forbidden"}} =
             write_bookmarks(%{ctx | user: outsider}, [item(%{"name" => "No"})])

    assert {:error, %{code: "insufficient_scope"}} =
             Mcp.call(ctx.user, ["travel:read"], "update_trip", %{})

    assert {:ok, created} =
             write_bookmarks(ctx, [
               item(%{"name" => "Delete me", "location" => %{"lat" => 1, "lon" => 2}})
             ])

    [bookmark] = Planning.list_bookmarked_places(ctx.trip)
    other = trip_fixture(ctx.user, %{}) |> then(&Planning.get_trip!(&1.id))

    assert {:error, %{code: "not_found"}} =
             write_bookmarks(%{ctx | trip: other, revision: Records.revision(other)}, [
               item(%{"name" => "Wrong trip"}) |> Map.put("id", bookmark.id)
             ])

    assert {:ok, _} =
             call(ctx.user, "delete_trip_items", %{
               "request_id" => Ecto.UUID.generate(),
               "trip_id" => ctx.trip.id,
               "expected_revision" => created.revision,
               "items" => [%{"type" => "bookmarked_place", "id" => bookmark.id}]
             })

    assert Repo.get(Location, bookmark.location.id) == nil
    assert Planning.list_bookmarked_places(ctx.trip) == []
  end
end
