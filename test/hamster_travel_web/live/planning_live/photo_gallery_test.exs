defmodule HamsterTravelWeb.Planning.PhotoGalleryTest do
  use HamsterTravelWeb.ConnCase

  import Phoenix.LiveViewTest
  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Planning

  setup do
    root = Path.join(System.tmp_dir!(), "photo-gallery-#{Ecto.UUID.generate()}")
    previous = Application.get_env(:waffle, :storage_dir_prefix)
    Application.put_env(:waffle, :storage_dir_prefix, root)

    on_exit(fn ->
      File.rm_rf!(root)

      if previous,
        do: Application.put_env(:waffle, :storage_dir_prefix, previous),
        else: Application.delete_env(:waffle, :storage_dir_prefix)
    end)

    user = user_fixture()
    trip = trip_fixture(user, %{})
    activity = activity_fixture(%{trip_id: trip.id, name: "Garden visit"})
    %{user: user, trip: trip, activity: activity}
  end

  test "uploads through the trip entity picker, shows previews, and browses the labeled trip gallery",
       %{
         conn: conn,
         user: user,
         trip: trip,
         activity: activity
       } do
    hotel = accommodation_fixture(%{trip_id: trip.id, name: "Riverside hotel"})
    transfer = transfer_fixture(%{trip_id: trip.id})
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")
    refute has_element?(view, "[data-photo-strip]")

    assert has_element?(
             view,
             "[data-photo-drop-id='#{activity.id}'][data-photo-drop-type='activity']"
           )

    view |> element("#trip-open-gallery") |> render_click()
    assert has_element?(view, "#photo-gallery-title", "Trip photos")
    assert has_element?(view, "#trip-photo-dialog", "No photos yet")
    assert has_element?(view, "#entity-photo-upload input[disabled]")

    assert has_element?(
             view,
             "#photo-upload-entity option[value='accommodation:#{hotel.id}']",
             "Riverside hotel"
           )

    assert has_element?(
             view,
             "#photo-upload-entity option[value='transfer:#{transfer.id}']",
             "Berlin → Hamburg"
           )

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "activity:#{activity.id}"})

    refute has_element?(view, "#entity-photo-upload input[disabled]")
    content = File.read!("test/support/fixtures/files/cover.jpg")

    upload =
      file_input(view, "#entity-photo-upload", :photos, [
        %{name: "garden.jpg", content: content, type: "image/jpeg"},
        %{name: "garden-2.jpg", content: content, type: "image/jpeg"}
      ])

    render_upload(upload, "garden.jpg")

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "accommodation:#{hotel.id}"})

    assert has_element?(
             view,
             "#photo-upload-entity option[value='activity:#{activity.id}'][selected]"
           )

    render_upload(upload, "garden-2.jpg")
    assert has_element?(view, "[data-photo-strip='activity-#{activity.id}'] img", "")
    assert has_element?(view, "[data-photo-label]", "Activity · Garden visit")

    assert has_element?(
             view,
             "#trip-tab-panel-activities [data-trip-budget] #trip-open-gallery",
             "2 photos"
           )

    assert length(Planning.list_photos(trip)) == 2
    assert Enum.all?(Planning.list_photos(trip), &(&1.activity_id == activity.id))
    view |> element("#trip-photo-dialog button[aria-label='Close gallery']") |> render_click()
    refute has_element?(view, "#entity-photo-upload")

    {:ok, _} = Planning.add_photo(trip, user, "accommodation", hotel.id, plug_upload())
    {:ok, _} = Planning.add_photo(trip, user, "transfer", transfer.id, plug_upload())
    render(view)
    view |> element("#trip-open-gallery") |> render_click()
    assert has_element?(view, "#photo-gallery-title", "Trip photos")
    assert has_element?(view, "#trip-photo-dialog", "of 4")

    for label <- [
          "Activity · Garden visit",
          "Hotel · Riverside hotel",
          "Transfer · Berlin → Hamburg"
        ] do
      assert render(view) =~ label
    end

    view |> element("#trip-photo-dialog button[aria-label='Next photo']") |> render_click()
    view |> element("#trip-photo-dialog button[aria-label='Remove photo']") |> render_click()
    assert length(Planning.list_photos(trip)) == 3
    assert has_element?(view, "#trip-photo-dialog", "of 3")
  end

  test "reader can browse and receives no upload or removal controls", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    {:ok, _} = Planning.add_photo(trip, user, "activity", activity.id, plug_upload())
    reader = user_fixture()
    {:ok, view, _} = live(log_in_user(conn, reader), ~p"/trips/#{trip.slug}?tab=activities")
    refute has_element?(view, "[data-photo-drop-type]")
    refute has_element?(view, "[data-photo-uploader]")

    refute has_element?(view, "#entity-photo-upload")
    view |> element("[data-photo-strip='activity-#{activity.id}'] button") |> render_click()
    assert has_element?(view, "[data-photo-label]", "Activity · Garden visit")
    refute has_element?(view, "#entity-photo-upload")
    refute has_element?(view, "#trip-photo-dialog button[aria-label='Remove photo']")
    view |> element("#trip-open-gallery") |> render_click()
    refute has_element?(view, "#photo-upload-entity")

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "activity:#{activity.id}"})

    refute has_element?(view, "#entity-photo-upload")
    photo = hd(Planning.list_photos(trip))
    view |> with_target("#trip-photo-gallery") |> render_hook("delete", %{"id" => photo.id})
    assert length(Planning.list_photos(trip)) == 1
  end

  test "rejects invalid files and forged entity selections", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    other = activity_fixture()
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("open", %{"type" => "activity", "entity_id" => other.id})

    refute has_element?(view, "#entity-photo-upload")

    refute has_element?(view, "#entity-photo-upload")
    view |> element("#trip-open-gallery") |> render_click()

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "activity:#{other.id}"})

    assert has_element?(view, "#entity-photo-upload input[disabled]")

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "activity:#{activity.id}"})

    upload =
      file_input(view, "#entity-photo-upload", :photos, [
        %{name: "bad.txt", content: "invalid", type: "text/plain"}
      ])

    assert {:error, [[_, :not_accepted]]} = render_upload(upload, "bad.txt")
    assert Planning.list_photos(trip) == []
  end

  test "refreshes an open gallery and its trip counter when an entity is removed", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    {:ok, _} = Planning.add_photo(trip, user, "activity", activity.id, plug_upload())
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
    view |> element("#trip-open-gallery") |> render_click()
    assert has_element?(view, "#trip-open-gallery", "1 photo")
    {:ok, _} = Planning.delete_activity(activity)
    render(view)
    assert has_element?(view, "#trip-open-gallery", "0 photos")
    assert has_element?(view, "#trip-photo-dialog", "No photos yet")
    refute has_element?(view, "[data-gallery-image]")
  end

  test "explains uploads when a trip has no photo destinations", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    {:ok, _} = Planning.delete_activity(activity)
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
    view |> element("#trip-open-gallery") |> render_click()

    assert has_element?(
             view,
             "#trip-photo-dialog",
             "Add an activity, transfer, or hotel to upload photos."
           )

    refute has_element?(view, "#photo-upload-entity")
    refute has_element?(view, "#entity-photo-upload")
  end

  test "clears the upload destination when the selected entity is deleted", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    hotel = accommodation_fixture(%{trip_id: trip.id})
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}")
    view |> element("#trip-open-gallery") |> render_click()

    view
    |> with_target("#trip-photo-gallery")
    |> render_hook("select_upload_entity", %{"upload_entity" => "activity:#{activity.id}"})

    refute has_element?(view, "#entity-photo-upload input[disabled]")
    {:ok, _} = Planning.delete_activity(activity)
    render(view)
    refute has_element?(view, "#photo-upload-entity option[value='activity:#{activity.id}']")
    assert has_element?(view, "#photo-upload-entity option[value='accommodation:#{hotel.id}']")
    assert has_element?(view, "#entity-photo-upload input[disabled]")
  end

  test "entity uploads show inline progress and finish independently without opening the gallery",
       %{
         conn: conn,
         user: user,
         trip: trip,
         activity: activity
       } do
    hotel = accommodation_fixture(%{trip_id: trip.id, start_day: 0, end_day: 0})
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")
    activity_uploader = "#activities-#{activity.id}-day-0-photo-upload"

    hotel_uploader =
      "[data-photo-drop-type=accommodation][data-photo-drop-id='#{hotel.id}'] [data-photo-uploader]"

    content = File.read!("test/e2e/fixtures/rotated.jpg")

    activity_upload =
      file_input(
        view,
        "#{activity_uploader}-form",
        "photos-#{String.trim_leading(activity_uploader, "#")}",
        [
          %{name: "garden.jpg", content: content, type: "image/jpeg"}
        ]
      )

    render_upload(activity_upload, "garden.jpg", 50)
    assert has_element?(view, "#{activity_uploader} progress:not([value='0']):not([value='100'])")
    assert has_element?(view, "#trip-photo-gallery[data-open=false]")

    hotel_upload =
      file_input(
        view,
        "#{hotel_uploader} form",
        "photos-accommodation-#{hotel.id}-day-0-photo-upload",
        [
          %{name: "hotel.jpg", content: content, type: "image/jpeg"}
        ]
      )

    render_upload(hotel_upload, "hotel.jpg", 50)
    assert has_element?(view, "#{hotel_uploader} progress:not([value='0']):not([value='100'])")
    render_upload(hotel_upload, "hotel.jpg", 50)
    assert has_element?(view, "#{activity_uploader} progress:not([value='0']):not([value='100'])")
    render_upload(activity_upload, "garden.jpg", 50)

    photos = Planning.list_photos(trip)
    assert length(Planning.entity_photos(photos, "activity", activity.id)) == 1
    assert length(Planning.entity_photos(photos, "accommodation", hotel.id)) == 1
    refute has_element?(view, "[data-photo-uploader] progress")
    assert has_element?(view, "#trip-photo-gallery[data-open=false]")
  end

  test "inline upload errors appear in the page notification", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")

    upload =
      file_input(
        view,
        "#activities-#{activity.id}-day-0-photo-upload-form",
        "photos-activities-#{activity.id}-day-0-photo-upload",
        [
          %{name: "invalid.txt", content: "invalid", type: "text/plain"}
        ]
      )

    assert {:error, [[_, :not_accepted]]} = render_upload(upload, "invalid.txt")
    view |> form("#activities-#{activity.id}-day-0-photo-upload-form") |> render_change()
    assert has_element?(view, "#flash[role=alert]", "Unsupported file type")
    assert has_element?(view, "#trip-photo-gallery[data-open=false]")
    refute has_element?(view, "[data-photo-uploader] progress")
    assert Planning.list_photos(trip) == []
  end

  test "inline uploads can be cancelled from their entity", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")
    uploader = "#activities-#{activity.id}-day-0-photo-upload"

    upload =
      file_input(view, "#{uploader}-form", "photos-#{String.trim_leading(uploader, "#")}", [
        %{
          name: "cancel.jpg",
          content: File.read!("test/e2e/fixtures/rotated.jpg"),
          type: "image/jpeg"
        }
      ])

    render_upload(upload, "cancel.jpg", 50)
    view |> element("#{uploader} button[aria-label='Cancel upload']") |> render_click()

    view
    |> with_target(uploader)
    |> render_hook("cancel", %{"ref" => hd(upload.entries)["ref"]})

    refute has_element?(view, "#{uploader} progress")
    refute has_element?(view, "#flash")
    assert Planning.list_photos(trip) == []
  end

  test "map planning hides thumbnails and photo buttons while keeping the trip gallery available",
       %{
         conn: conn,
         user: user,
         trip: trip,
         activity: activity
       } do
    hotel =
      accommodation_fixture(%{
        trip_id: trip.id,
        start_day: 0,
        end_day: 0,
        location: %{lat: 52.52, lon: 13.41}
      })

    {:ok, _} = Planning.add_photo(trip, user, "activity", activity.id, plug_upload())
    {:ok, _} = Planning.add_photo(trip, user, "accommodation", hotel.id, plug_upload())

    {:ok, view, _} =
      live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities&view=map")

    assert has_element?(view, "#map-activity-#{activity.id}")
    assert has_element?(view, "[data-map-hotel-endpoint]")
    refute has_element?(view, "#trip-activity-map [data-photo-strip]")

    refute has_element?(view, "#trip-activity-map [data-photo-upload-button]")
    assert has_element?(view, "#map-activity-#{activity.id} [phx-click=map_edit]")

    view |> element("#trip-open-gallery") |> render_click()
    assert has_element?(view, "#trip-photo-dialog", "of 2")
    assert length(Planning.list_photos(trip)) == 2
  end

  test "each entity offers a photo upload immediately before its edit action", %{
    conn: conn,
    user: user,
    trip: trip,
    activity: activity
  } do
    hotel = accommodation_fixture(%{trip_id: trip.id, start_day: 0, end_day: 0})
    transfer = transfer_fixture(%{trip_id: trip.id})
    {:ok, view, _} = live(log_in_user(conn, user), ~p"/trips/#{trip.slug}?tab=activities")

    for {type, entity} <- [
          {"activity", activity},
          {"accommodation", hotel},
          {"transfer", transfer}
        ] do
      button =
        "[data-photo-upload-button][phx-value-type='#{type}'][phx-value-entity_id='#{entity.id}']"

      assert has_element?(view, "#{button} + [phx-click=edit]")
      view |> element(button) |> render_click()
      assert has_element?(view, "#entity-photo-upload input[type=file]:not([disabled])")
      assert has_element?(view, "#trip-photo-dialog", "No photos yet")
      view |> element("[data-gallery-close]") |> render_click()
    end

    reader = user_fixture()

    {:ok, reader_view, _} =
      live(log_in_user(conn, reader), ~p"/trips/#{trip.slug}?tab=activities")

    refute has_element?(reader_view, "[data-photo-upload-button]")
  end

  defp plug_upload do
    %Plug.Upload{
      path: "test/support/fixtures/files/cover.jpg",
      filename: "cover.jpg",
      content_type: "image/jpeg"
    }
  end
end
