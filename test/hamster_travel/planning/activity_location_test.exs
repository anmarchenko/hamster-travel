defmodule HamsterTravel.Planning.ActivityLocationTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp.Records
  alias HamsterTravel.Planning

  defp location do
    %{
      lat: 48.86,
      lon: 2.33,
      location_source: :geoapify_place,
      location_provider_id: "museum-1",
      location_attribution: %{"provider" => "geoapify"}
    }
  end

  test "unlocated activities work, while coordinate pairs and ranges are validated" do
    trip = trip_fixture()
    params = %{name: "Picnic", day_index: 0, priority: 2}
    assert {:ok, activity} = Planning.create_activity(trip, params)
    assert is_nil(activity.lat)

    for attrs <- [%{lat: 10}, %{lon: 10}, %{lat: 91, lon: 0}, %{lat: 0, lon: -181}] do
      assert {:error, _changeset} =
               Planning.update_activity(activity, Map.put(attrs, :location_source, :manual))
    end

    assert {:ok, point} =
             Planning.update_activity(activity, %{lat: 0, lon: 0, location_source: :manual})

    assert point.lat == 0
    assert point.lon == 0
  end

  test "renaming preserves the selected point, but editing its address invalidates it" do
    activity = activity_fixture(Map.merge(location(), %{address: "Paris"}))

    assert {:ok, renamed} =
             Planning.update_activity(activity, %{name: "Museum with the kids", priority: 3})

    assert renamed.lat == activity.lat
    assert renamed.location_provider_id == "museum-1"

    assert {:ok, changed} = Planning.update_activity(renamed, %{address: "Berlin"})
    assert is_nil(changed.lat)
    assert is_nil(changed.lon)
    assert is_nil(changed.location_source)
    assert is_nil(changed.location_provider_id)
    assert changed.location_attribution == activity.location_attribution
  end

  test "a newly confirmed address and point can be saved together" do
    activity = activity_fixture(Map.merge(location(), %{address: "Paris"}))

    assert {:ok, updated} =
             Planning.update_activity(activity, %{address: "Berlin", lat: 52.52, lon: 13.4})

    assert updated.lat == 52.52
    assert updated.lon == 13.4
  end

  test "copy and MCP reads preserve selected location/provenance" do
    user = user_fixture()
    trip = trip_fixture(user, %{})
    activity_fixture(Map.merge(location(), %{trip_id: trip.id, day_index: 0}))
    trip = Planning.get_trip!(trip.id)

    attrs =
      Map.take(
        trip,
        ~w(name dates_unknown start_date end_date duration currency status private people_count)a
      )

    assert {:ok, copied} = Planning.create_trip(Map.put(attrs, :name, "Copy"), user, trip)
    [activity] = Planning.get_trip!(copied.id).activities
    assert activity.location_provider_id == "museum-1"
    assert activity.lat == 48.86
    assert Records.serialize(activity, :activities).lat == 48.86
  end
end
