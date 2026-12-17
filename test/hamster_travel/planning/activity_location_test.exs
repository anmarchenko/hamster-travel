defmodule HamsterTravel.Planning.ActivityLocationTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning

  defp location do
    %{
      address: "Paris",
      lat: 48.86,
      lon: 2.33,
      location_source: :geoapify_place,
      location_provider_id: "museum-1",
      location_attribution: %{"provider" => "geoapify"}
    }
  end

  test "activities save with a name alone and supplied points are validated" do
    trip = trip_fixture()

    assert {:ok, activity} =
             Planning.create_activity(trip, %{name: "Picnic", day_index: 0, priority: 2})

    assert is_nil(activity.location)

    for attrs <- [%{lat: 10}, %{lon: 10}, %{lat: 91, lon: 0}, %{lat: 0, lon: -181}] do
      assert {:error, _} = Planning.update_activity(activity, %{location: attrs})
    end

    assert {:ok, point} = Planning.update_activity(activity, %{location: %{lat: 0, lon: 0}})
    assert point.location.lat == 0
    assert point.location.lon == 0
    assert Planning.get_activity!(point.id).location.id == point.location.id
    assert {:ok, _} = Planning.delete_activity(point)
    refute Repo.get(Planning.Location, point.location.id)
  end

  test "renaming preserves the point and an address edit clears obsolete coordinates" do
    activity = activity_fixture(%{location: location()})

    assert {:ok, renamed} =
             Planning.update_activity(activity, %{name: "Museum with the kids", priority: 3})

    assert renamed.location.id == activity.location.id
    assert renamed.location.lat == activity.location.lat
    assert renamed.location.location_provider_id == "museum-1"

    assert {:ok, changed} = Planning.update_activity(renamed, %{location: %{address: "Berlin"}})
    assert changed.location.address == "Berlin"
    assert is_nil(changed.location.lat)
    assert is_nil(changed.location.lon)
    assert is_nil(changed.location.location_source)
    assert is_nil(changed.location.location_provider_id)
    assert is_nil(changed.location.location_attribution)
  end

  test "a newly confirmed address and point can be saved together" do
    activity = activity_fixture(%{location: location()})

    assert {:ok, updated} =
             Planning.update_activity(activity, %{
               location: %{address: "Berlin", lat: 52.52, lon: 13.4}
             })

    assert updated.location.lat == 52.52
    assert updated.location.lon == 13.4
  end

  test "copy and MCP reads preserve independent location data" do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    original = activity_fixture(%{location: location(), trip_id: trip.id, day_index: 0})
    trip = Planning.get_trip!(trip.id)

    attrs =
      Map.take(
        trip,
        ~w(name dates_unknown start_date end_date duration currency status private people_count)a
      )

    assert {:ok, copy} = Planning.create_trip(Map.put(attrs, :name, "Copy"), user, trip)
    [activity] = Planning.get_trip!(copy.id).activities
    assert activity.location.location_provider_id == "museum-1"
    refute activity.location.id == original.location.id
    assert {:ok, _} = Planning.update_activity(activity, %{location: %{address: "Berlin"}})
    assert Planning.get_activity!(original.id).location.address == original.location.address
    assert Records.serialize(activity, :activities).lat == 48.86
  end
end
