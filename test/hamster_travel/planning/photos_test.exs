defmodule HamsterTravel.Planning.PhotosTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures
  import ExUnit.CaptureLog

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.{Photo, TripTombstone}

  defmodule DeniedStorage do
    @behaviour Waffle.Storage

    @impl true
    def put(_definition, _version, _file_and_scope) do
      {:error,
       {:http_error, 403,
        %{
          body: "<Error><Code>AccessDenied</Code><Message>PutObject is denied</Message></Error>",
          headers: [{"set-cookie", "private-response-value"}]
        }}}
    end

    @impl true
    def url(_definition, _version, _file_and_scope), do: ""

    @impl true
    def delete(_definition, _version, _file_and_scope), do: :ok
  end

  setup do
    root = Path.join(System.tmp_dir!(), "trip-photos-#{Ecto.UUID.generate()}")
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
    %{user: user, trip: trip, upload: upload()}
  end

  test "stores multiple photos on each entity with unique image paths", %{
    user: user,
    trip: trip,
    upload: upload
  } do
    entities = [
      {"activity", activity_fixture(%{trip_id: trip.id})},
      {"transfer", transfer_fixture(%{trip_id: trip.id})},
      {"accommodation", accommodation_fixture(%{trip_id: trip.id})}
    ]

    for {type, entity} <- entities do
      assert {:ok, first} = Planning.add_photo(trip, user, type, entity.id, upload)
      assert {:ok, second} = Planning.add_photo(trip, user, type, entity.id, upload)
      refute first.storage_key == second.storage_key
      assert first.file.file_name == "cover.jpg"

      assert Planning.photo_url(first, :thumb) =~
               "uploads/trips/photos/#{first.storage_key}/photo_thumb.jpg"

      assert Planning.photo_url(first, :display) =~ "photo_display.jpg"
      assert length(Planning.entity_photos(Planning.list_photos(trip), type, entity.id)) == 2
    end

    assert length(Planning.get_trip!(trip.id).photos) == 6
  end

  test "checks current participation and entity ownership for uploads and deletion", %{
    user: user,
    trip: trip,
    upload: upload
  } do
    outsider = user_fixture()
    activity = activity_fixture(%{trip_id: trip.id})
    other_activity = activity_fixture()

    assert {:error, :unauthorized} =
             Planning.add_photo(trip, outsider, "activity", activity.id, upload)

    assert {:error, :unauthorized} =
             Planning.add_photo(trip, nil, "activity", activity.id, upload)

    assert {:error, :not_found} =
             Planning.add_photo(trip, user, "activity", other_activity.id, upload)

    assert {:error, :not_found} = Planning.add_photo(trip, user, "unknown", activity.id, upload)
    assert {:error, :not_found} = Planning.add_photo(trip, user, "activity", "bad", upload)
    assert {:error, :not_found} = Planning.add_photo(trip, user, "activity", nil, upload)
    assert {:ok, photo} = Planning.add_photo(trip, user, "activity", activity.id, upload)
    assert {:error, :unauthorized} = Planning.delete_photo(trip, outsider, photo.id)
    other_trip = trip_fixture(user, %{})
    assert {:error, :not_found} = Planning.delete_photo(other_trip, user, photo.id)
    assert {:error, :not_found} = Planning.delete_photo(trip, user, "invalid")
    assert {:ok, _} = Planning.delete_photo(trip, user, photo.id)
    assert Planning.list_photos(trip) == []
  end

  test "rejects unsupported, empty and oversized files", %{user: user, trip: trip, upload: upload} do
    activity = activity_fixture(%{trip_id: trip.id})

    assert {:error, :invalid_upload} =
             Planning.add_photo(trip, user, "activity", activity.id, %{
               upload
               | filename: "file.svg"
             })

    path = Path.join(System.tmp_dir!(), "empty-#{Ecto.UUID.generate()}.jpg")
    File.write!(path, "")
    on_exit(fn -> File.rm(path) end)

    assert {:error, :invalid_upload} =
             Planning.add_photo(trip, user, "activity", activity.id, %{upload | path: path})

    File.write!(path, :binary.copy(<<0>>, 25_000_001))

    assert {:error, :invalid_upload} =
             Planning.add_photo(trip, user, "activity", activity.id, %{upload | path: path})
  end

  test "logs the storage failure cause and upload identifiers without response headers", %{
    user: user,
    trip: trip,
    upload: upload
  } do
    activity = activity_fixture(%{trip_id: trip.id})
    storage = Application.fetch_env!(:waffle, :storage)
    Application.put_env(:waffle, :storage, DeniedStorage)
    on_exit(fn -> Application.put_env(:waffle, :storage, storage) end)

    log =
      capture_log(fn ->
        assert {:error, _} = Planning.add_photo(trip, user, "activity", activity.id, upload)
      end)

    assert log =~ "Photo upload failed: stage=store"
    assert log =~ "trip_id=#{trip.id}"
    assert log =~ "storage_key="
    assert log =~ ~s(file="cover.jpg")
    assert log =~ "403"
    assert log =~ "AccessDenied"
    assert log =~ "PutObject is denied"
    refute log =~ "private-response-value"
    assert Planning.list_photos(trip) == []
  end

  test "rechecks participation when an editor has an older trip snapshot", %{
    trip: trip,
    upload: upload
  } do
    editor = user_fixture()
    activity = activity_fixture(%{trip_id: trip.id})
    participant = Repo.insert!(%Planning.TripParticipant{trip_id: trip.id, user_id: editor.id})
    old_trip = Planning.get_trip!(trip.id)
    assert {:ok, photo} = Planning.add_photo(old_trip, editor, "activity", activity.id, upload)
    Repo.delete!(participant)

    assert {:error, :unauthorized} =
             Planning.add_photo(old_trip, editor, "activity", activity.id, upload)

    assert {:error, :unauthorized} = Planning.delete_photo(old_trip, editor, photo.id)
  end

  test "photos follow their entities through trip copying and restoration", %{
    user: user,
    trip: trip,
    upload: upload
  } do
    for {type, entity} <- [
          {"activity", activity_fixture(%{trip_id: trip.id})},
          {"transfer", transfer_fixture(%{trip_id: trip.id})},
          {"accommodation", accommodation_fixture(%{trip_id: trip.id})}
        ] do
      assert {:ok, _} = Planning.add_photo(trip, user, type, entity.id, upload)
    end

    original = Planning.get_trip!(trip.id)

    attrs = %{
      name: "Copy",
      dates_unknown: true,
      duration: 3,
      currency: "EUR",
      status: "1_planned",
      people_count: 2
    }

    assert {:ok, copy} = Planning.create_trip(attrs, user, original)
    copied = Planning.list_photos(copy)
    assert length(copied) == 3

    assert Enum.sort(Enum.map(copied, & &1.storage_key)) ==
             Enum.sort(Enum.map(original.photos, & &1.storage_key))

    assert Enum.all?(copied, &(&1.activity_id != hd(original.activities).id))
    assert {:ok, _} = Planning.delete_trip(original)
    assert Planning.list_photos(original) == []
    tombstone = Repo.get_by!(TripTombstone, original_slug: original.slug)
    assert {:ok, restored} = Planning.restore_trip_from_tombstone(tombstone)
    assert length(Planning.list_photos(restored)) == 3
    assert {:ok, _} = Planning.delete_photo(copy, user, hd(copied).id)
    assert length(Planning.list_photos(restored)) == 3
  end

  test "deleting an entity removes its gallery records", %{user: user, trip: trip, upload: upload} do
    activity = activity_fixture(%{trip_id: trip.id})
    {:ok, photo} = Planning.add_photo(trip, user, "activity", activity.id, upload)
    assert {:ok, _} = Planning.delete_activity(activity)
    refute Repo.get(Photo, photo.id)
  end

  defp upload do
    %Plug.Upload{
      path: "test/support/fixtures/files/cover.jpg",
      filename: "cover.jpg",
      content_type: "image/jpeg"
    }
  end
end
