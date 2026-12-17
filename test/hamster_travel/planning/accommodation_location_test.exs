defmodule HamsterTravel.Planning.AccommodationLocationTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning

  defp location do
    %{
      address: "Tokyo",
      lat: 35.692,
      lon: 139.691,
      location_source: :geoapify_place,
      location_provider_id: "hotel-1",
      location_attribution: %{"provider" => "geoapify"}
    }
  end

  test "hotels save with a name alone and supplied points are validated" do
    trip = trip_fixture()

    assert {:ok, hotel} =
             Planning.create_accommodation(trip, %{name: "Hotel TBD", start_day: 0, end_day: 2})

    assert is_nil(hotel.location)
    assert {:ok, _} = Planning.update_accommodation(hotel, %{note: "Book later"})

    for attrs <- [%{lat: 10}, %{lon: 10}, %{lat: 91, lon: 0}, %{lat: 0, lon: -181}] do
      assert {:error, _} = Planning.update_accommodation(hotel, %{location: attrs})
    end

    assert {:ok, at_origin} = Planning.update_accommodation(hotel, %{location: %{lat: 0, lon: 0}})
    assert at_origin.location.lat == 0
    assert at_origin.location.location_source == :manual
    assert {:ok, cleared} = Planning.update_accommodation(at_origin, %{location: nil})
    assert is_nil(cleared.location)
    refute Repo.get(Planning.Location, at_origin.location.id)
  end

  test "renaming keeps a point and an address edit clears obsolete coordinates" do
    hotel = accommodation_fixture(%{location: location()})

    assert {:ok, renamed} =
             Planning.update_accommodation(hotel, %{name: "Family room", note: "Keep booking"})

    assert renamed.location.id == hotel.location.id
    assert renamed.location.location_provider_id == "hotel-1"

    assert {:ok, changed} =
             Planning.update_accommodation(renamed, %{location: %{address: "Osaka"}})

    assert changed.location.address == "Osaka"
    assert is_nil(changed.location.lat)
    assert is_nil(changed.location.location_provider_id)
    assert changed.note == "Keep booking"

    assert {:error, _} =
             Planning.update_accommodation(hotel, %{location: %{address: "Osaka", lat: 10}})
  end

  test "moving and explicitly clearing coordinates remove provider provenance" do
    hotel = accommodation_fixture(%{location: location()})

    assert {:ok, moved} =
             Planning.update_accommodation(hotel, %{location: %{lat: 36.0, lon: 140.0}})

    assert moved.location.location_source == :manual
    assert is_nil(moved.location.location_provider_id)

    assert {:ok, cleared} =
             Planning.update_accommodation(moved, %{location: %{lat: nil, lon: nil}})

    assert cleared.location.address == "Tokyo"
    assert is_nil(cleared.location.lat)
    assert is_nil(cleared.location.location_source)
  end

  test "copying and MCP snapshots preserve independent optional locations and revisions" do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    hotel = accommodation_fixture(%{location: location(), trip_id: trip.id})
    accommodation_fixture(%{trip_id: trip.id, location: nil})
    trip = Planning.get_trip!(trip.id)
    revision = Records.revision(trip)

    attrs =
      Map.take(
        trip,
        ~w(name dates_unknown start_date end_date duration currency status private people_count)a
      )

    assert {:ok, copy} = Planning.create_trip(Map.put(attrs, :name, "Copy"), user, trip)
    copied = Planning.get_trip!(copy.id).accommodations
    copied_hotel = Enum.find(copied, & &1.location)
    assert copied_hotel.location.lat == hotel.location.lat
    refute copied_hotel.location.id == hotel.location.id
    assert Enum.any?(copied, &is_nil(&1.location))
    assert Records.serialize(hotel, :accommodations).lat == hotel.location.lat
    assert {:ok, _} = Planning.update_accommodation(hotel, %{location: %{lat: 36.0, lon: 140.0}})
    refute Records.revision(Planning.get_trip!(trip.id)) == revision
    assert Planning.get_accommodation!(copied_hotel.id).location.lat == hotel.location.lat
    assert {:ok, _} = Planning.delete_accommodation(copied_hotel)
    refute Repo.get(Planning.Location, copied_hotel.location.id)
    assert Repo.get(Planning.Location, hotel.location.id)
  end

  test "trip restoration preserves locations, metadata-only rows, and unlocated records" do
    trip = trip_fixture()
    hotel = accommodation_fixture(%{trip_id: trip.id, location: location()})

    activity =
      activity_fixture(%{
        trip_id: trip.id,
        location: %{location_attribution: %{"legacy" => true}}
      })

    accommodation_fixture(%{trip_id: trip.id, name: "TBD", location: nil})

    assert {:ok, _} = Planning.delete_trip(trip)
    tombstone = Repo.get_by!(Planning.TripTombstone, original_slug: to_string(trip.slug))
    assert {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)
    restored = Planning.get_trip!(restored.id)
    restored_hotel = Enum.find(restored.accommodations, &(&1.name == hotel.name))
    fields = Planning.Location.fields()
    assert Map.take(restored_hotel.location, fields) == Map.take(hotel.location, fields)
    assert [restored_activity] = restored.activities
    assert Map.take(restored_activity.location, fields) == Map.take(activity.location, fields)
    assert Enum.find(restored.accommodations, &(&1.name == "TBD")).location == nil
  end

  test "old tombstones with a free-text address restore into the association" do
    trip = trip_fixture()
    accommodation_fixture(%{trip_id: trip.id})
    assert {:ok, _} = Planning.delete_trip(trip)
    tombstone = Repo.get_by!(Planning.TripTombstone, original_slug: to_string(trip.slug))
    [hotel] = tombstone.payload["accommodations"]
    legacy = hotel |> Map.delete("location") |> Map.put("address", "Old hotel address")
    payload = Map.put(tombstone.payload, "accommodations", [legacy])
    tombstone = tombstone |> Ecto.Changeset.change(payload: payload) |> Repo.update!()

    assert {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)
    [hotel] = Planning.get_trip!(restored.id).accommodations
    assert hotel.location.address == "Old hotel address"
    assert is_nil(hotel.location.lat)
  end
end
