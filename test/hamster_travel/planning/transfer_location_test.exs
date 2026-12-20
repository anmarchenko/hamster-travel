defmodule HamsterTravel.Planning.TransferLocationTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning

  defp point(id) do
    %{
      lat: 52.36,
      lon: 13.50,
      location_source: :geoapify_place,
      location_provider_id: id,
      location_attribution: %{"provider" => "geoapify"}
    }
  end

  test "free-form station names and empty endpoints remain valid" do
    transfer = transfer_fixture(%{departure_station: "Pickup by the park", arrival_station: nil})
    assert transfer.departure_station == "Pickup by the park"
    assert is_nil(transfer.departure_location)
    assert is_nil(transfer.arrival_location)
    assert {:ok, edited} = Planning.update_transfer(transfer, %{arrival_station: "Bus stand 4"})
    assert edited.arrival_station == "Bus stand 4"
    assert is_nil(edited.arrival_location)
  end

  test "endpoints persist independently and unrelated booking edits preserve both points" do
    transfer =
      transfer_fixture(%{departure_location: point("from"), arrival_location: point("to")})

    revision = Records.revision(Planning.get_trip!(transfer.trip_id))

    assert {:ok, edited} =
             Planning.update_transfer(transfer, %{note: "Keep the family booking", carrier: "DB"})

    assert edited.departure_location.id == transfer.departure_location.id
    assert edited.arrival_location.id == transfer.arrival_location.id
    assert edited.departure_location.location_provider_id == "from"

    assert {:ok, moved} =
             Planning.update_transfer(edited, %{departure_station: "Different station"})

    assert is_nil(moved.departure_location)
    assert moved.arrival_location.id == transfer.arrival_location.id
    refute Repo.get(Planning.Location, transfer.departure_location.id)
    refute Records.revision(Planning.get_trip!(transfer.trip_id)) == revision

    assert Records.serialize(edited, :transfers).departure_location.lat ==
             transfer.departure_location.lat

    refute Map.has_key?(Records.serialize(edited, :transfers).departure_location, :address)
  end

  test "city or mode changes invalidate obsolete locations and retain station text" do
    transfer =
      transfer_fixture(%{departure_location: point("from"), arrival_location: point("to")})

    assert {:ok, changed} =
             Planning.update_transfer(transfer, %{departure_city_id: transfer.arrival_city_id})

    assert is_nil(changed.departure_location)
    assert changed.arrival_location.id == transfer.arrival_location.id
    assert {:ok, bus} = Planning.update_transfer(changed, %{transport_mode: "bus"})
    assert bus.departure_station == transfer.departure_station
    assert bus.arrival_station == transfer.arrival_station
    assert is_nil(bus.arrival_location)
  end

  test "supplied coordinates are validated and deleting a transfer deletes its points" do
    transfer = transfer_fixture()

    for attrs <- [%{lat: 1}, %{lon: 1}, %{lat: 91, lon: 1}, %{lat: 1, lon: 181}] do
      assert {:error, _} = Planning.update_transfer(transfer, %{departure_location: attrs})
    end

    assert {:ok, located} =
             Planning.update_transfer(transfer, %{
               departure_location: point("from"),
               arrival_location: point("to")
             })

    assert {:ok, _} = Planning.delete_transfer(located)
    refute Repo.get(Planning.Location, located.departure_location.id)
    refute Repo.get(Planning.Location, located.arrival_location.id)
  end

  test "trip copies and restoration preserve independently owned endpoint points" do
    user = user_fixture()
    trip = trip_fixture(user, %{})

    original =
      transfer_fixture(%{
        trip_id: trip.id,
        departure_location: point("from"),
        arrival_location: point("to")
      })

    trip = Planning.get_trip!(trip.id)

    attrs =
      Map.take(
        trip,
        ~w(name dates_unknown start_date end_date duration currency status private people_count)a
      )

    assert {:ok, copy} = Planning.create_trip(Map.put(attrs, :name, "Copy"), user, trip)
    [copied] = Planning.get_trip!(copy.id).transfers
    assert copied.departure_location.location_provider_id == "from"
    refute copied.departure_location.id == original.departure_location.id
    refute copied.arrival_location.id == original.arrival_location.id
    assert {:ok, _} = Planning.delete_trip(trip)
    tombstone = Repo.get_by!(Planning.TripTombstone, original_slug: to_string(trip.slug))
    assert {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)
    [transfer] = Planning.get_trip!(restored.id).transfers
    assert transfer.departure_location.location_provider_id == "from"
    assert transfer.arrival_location.location_provider_id == "to"
  end
end
