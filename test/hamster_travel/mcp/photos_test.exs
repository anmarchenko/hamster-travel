defmodule HamsterTravel.Mcp.PhotosTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Mcp, Planning}
  alias HamsterTravel.Mcp.{PhotoDownload, Receipt, Records}

  @scopes ~w(travel:read travel:write)

  defmodule TrackingSource do
    @behaviour HamsterTravel.Mcp.PhotoSource
    def download(file, path) do
      send(self(), {:temporary_photo, path})
      HamsterTravel.Mcp.PhotoDownload.download(file, path)
    end
  end

  setup do
    root = Path.join(System.tmp_dir!(), "mcp-photo-storage-#{Ecto.UUID.generate()}")
    put_env(:waffle, :storage_dir_prefix, root)
    put_env(:hamster_travel, :mcp_photo_source, TrackingSource)
    put_env(:hamster_travel, :mcp_photo_req_options, plug: {Req.Test, PhotoDownload})
    on_exit(fn -> File.rm_rf!(root) end)
    image = File.read!("test/e2e/fixtures/rotated.jpg")

    Req.Test.stub(PhotoDownload, fn conn ->
      send(self(), {:download, conn.request_path})
      conn |> Plug.Conn.put_resp_content_type("image/jpeg") |> Plug.Conn.send_resp(200, image)
    end)

    user = user_fixture()
    trip = trip_fixture(user, %{})
    activity = activity_fixture(%{trip_id: trip.id, name: "Garden", day_index: 1})
    %{user: user, trip: trip, activity: activity, root: root, image: image}
  end

  test "advertises native ChatGPT photo attachments with the complete file schema" do
    tool = Enum.find(Mcp.tools(), &(&1["name"] == "upload_trip_photos"))
    assert tool["_meta"]["openai/fileParams"] == ["photos"]
    assert tool["securitySchemes"] == [%{"type" => "oauth2", "scopes" => ["travel:write"]}]
    assert tool["annotations"]["idempotentHint"]
    refute tool["annotations"]["destructiveHint"]
    schema = tool["inputSchema"]["properties"]["photos"]
    assert {schema["minItems"], schema["maxItems"]} == {1, 10}

    assert Enum.sort(Map.keys(schema["items"]["properties"])) ==
             ~w(download_url file_id file_name mime_type)

    assert Enum.sort(schema["items"]["required"]) == ~w(download_url file_id)
  end

  test "uploads photos for every supported entity and returns labels and image URLs", ctx do
    for {type, entity} <- [
          {"activity", ctx.activity},
          {"transfer", transfer_fixture(%{trip_id: ctx.trip.id})},
          {"accommodation", accommodation_fixture(%{trip_id: ctx.trip.id})}
        ] do
      args = args(ctx.trip, type, entity.id, [file("one"), file("two")])
      assert {:ok, result} = upload(ctx.user, args)
      refute result.revision == args["expected_revision"]
      assert length(result.photos) == 2
      assert Enum.all?(result.photos, &(&1.entity.type == type and &1.entity.id == entity.id))
      assert Enum.all?(result.photos, &String.contains?(&1.url, "photo_display.jpg"))
      assert Enum.all?(result.photos, &String.contains?(&1.thumbnail_url, "photo_thumb.jpg"))
      assert Enum.all?(result.photos, &(&1.entity.name != ""))
      assert Planning.get_trip!(ctx.trip.id).name == ctx.trip.name
    end

    assert length(Planning.list_photos(ctx.trip)) == 6
    assert_receive {:temporary_photo, path}
    refute File.exists?(path)
  end

  test "accepts omitted optional filename and MIME metadata", ctx do
    photo = Map.drop(file("one"), ["file_name", "mime_type"])

    assert {:ok, %{photos: [saved]}} =
             upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [photo]))

    assert saved.file_name == "photo.jpg"
  end

  test "retries use stable file IDs and accept a refreshed signed download URL", ctx do
    args = args(ctx.trip, "activity", ctx.activity.id, [file("one")])
    assert {:ok, first} = upload(ctx.user, args)
    assert_receive {:download, "/one"}

    refreshed =
      put_in(
        args,
        ["photos", Access.at(0), "download_url"],
        "https://files.oaiusercontent.com/one?token=fresh"
      )

    assert {:ok, replayed} = upload(ctx.user, refreshed)
    assert Jason.decode!(Jason.encode!(first)) == replayed
    refute_receive {:download, _}
    assert length(Planning.list_photos(ctx.trip)) == 1
    changed = put_in(refreshed, ["photos", Access.at(0), "file_id"], "different-file")
    assert {:error, %{code: "idempotency_conflict"}} = upload(ctx.user, changed)
  end

  test "rejects stale revisions and inaccessible targets before downloading", ctx do
    args = args(ctx.trip, "activity", ctx.activity.id, [file("one")])

    assert {:error, %{code: "revision_conflict"}} =
             upload(ctx.user, %{args | "expected_revision" => "stale"})

    assert {:error, %{code: "forbidden"}} = upload(user_fixture(), args)
    private = trip_fixture(%{private: true})
    assert {:error, %{code: "not_found"}} = upload(ctx.user, %{args | "trip_id" => private.id})
    other_activity = activity_fixture()

    assert {:error, %{code: "not_found"}} =
             upload(ctx.user, %{args | "entity_id" => other_activity.id})

    assert {:error, %{code: "insufficient_scope"}} =
             Mcp.call(ctx.user, ["travel:read"], "upload_trip_photos", args)

    refute_receive {:download, _}
  end

  test "bounds batches and validates file IDs", ctx do
    base = args(ctx.trip, "activity", ctx.activity.id, [file("one")])

    for photos <- [
          [],
          List.duplicate(file("one"), 11),
          [file("one"), file("one")],
          [%{file("one") | "file_id" => " "}]
        ] do
      assert {:error, %{code: "invalid_arguments"}} =
               upload(ctx.user, %{base | "photos" => photos})
    end

    refute_receive {:download, _}
  end

  test "rejects local hosts, userinfo, redirects and non-HTTPS file URLs", ctx do
    for url <- [
          "file:///etc/passwd",
          "http://files.oaiusercontent.com/one",
          "https://localhost/one",
          "https://127.0.0.1/one",
          "https://files.oaiusercontent.com.evil.example/one",
          "https://files.oaiusercontent.com@127.0.0.1/one",
          "https://files.oaiusercontent.com:444/one"
        ] do
      photo = %{file("one") | "download_url" => url}

      assert {:error, %{code: "invalid_arguments"}} =
               upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [photo]))
    end

    refute_receive {:download, _}
    Req.Test.stub(PhotoDownload, &Plug.Conn.resp(&1, 302, ""))

    assert {:error, %{code: "photo_download_failed"}} =
             upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [file("one")]))
  end

  test "failed batches roll back rows and stored files and clean temporary downloads", ctx do
    Req.Test.stub(PhotoDownload, fn conn ->
      if conn.request_path == "/bad",
        do: Plug.Conn.send_resp(conn, 403, "expired"),
        else: Plug.Conn.send_resp(conn, 200, ctx.image)
    end)

    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{ctx.trip.id}")
    args = args(ctx.trip, "activity", ctx.activity.id, [file("one"), file("bad")])
    assert {:error, %{code: "photo_download_failed", index: 1}} = upload(ctx.user, args)
    assert Planning.list_photos(ctx.trip) == []

    assert Path.wildcard(Path.join(ctx.root, "uploads/trips/photos/**/*"))
           |> Enum.filter(&File.regular?/1) == []

    refute Repo.get_by(Receipt, request_id: args["request_id"])
    assert Records.revision(Planning.get_trip!(ctx.trip.id)) == args["expected_revision"]

    for _ <- 1..2 do
      assert_receive {:temporary_photo, path}
      refute File.exists?(path)
    end

    refute_receive {[:photo, _], _}
    refute_receive {[:trip, :updated], _}
  end

  test "dry runs validate photos and clean all files while a saved upload notifies viewers",
       ctx do
    args = args(ctx.trip, "activity", ctx.activity.id, [file("one")])
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{ctx.trip.id}")
    assert {:ok, %{dry_run: true, photos: [_]}} = upload(ctx.user, Map.put(args, "dry_run", true))
    assert Planning.list_photos(ctx.trip) == []

    assert Path.wildcard(Path.join(ctx.root, "uploads/trips/photos/**/*"))
           |> Enum.filter(&File.regular?/1) == []

    refute Repo.get_by(Receipt, request_id: args["request_id"])
    refute_receive {[:trip, :updated], _}
    assert {:ok, _} = upload(ctx.user, args)
    assert_receive {[:trip, :updated], _}
    assert length(Planning.list_photos(ctx.trip)) == 1

    assert Path.wildcard(Path.join(ctx.root, "uploads/trips/photos/**/*"))
           |> Enum.any?(&File.regular?/1)
  end

  test "limits declared and streamed photo sizes", ctx do
    for body <- ["small", :binary.copy(<<0>>, 25_000_001)] do
      Req.Test.stub(PhotoDownload, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("content-length", "25000001")
        |> Plug.Conn.send_resp(200, body)
      end)

      assert {:error, %{code: "photo_too_large"}} =
               upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [file("one")]))
    end

    assert Planning.list_photos(ctx.trip) == []
  end

  test "rejects empty and unsupported files and invalid image contents", ctx do
    Req.Test.stub(PhotoDownload, &Plug.Conn.send_resp(&1, 200, ""))

    assert {:error, %{code: "invalid_arguments"}} =
             upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [file("one")]))

    Req.Test.stub(PhotoDownload, &Plug.Conn.send_resp(&1, 200, "bad data"))
    bad_name = %{file("one") | "file_name" => "photo.svg"}

    assert {:error, %{code: "invalid_arguments"}} =
             upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [bad_name]))

    put_env(:hamster_travel, :waffle_skip_processing, false)

    assert {:error, %{code: "photo_upload_failed"}} =
             upload(ctx.user, args(ctx.trip, "activity", ctx.activity.id, [file("one")]))

    assert Planning.list_photos(ctx.trip) == []
  end

  test "a removed participant cannot finish an in-flight upload", ctx do
    editor = user_fixture()

    participant =
      Repo.insert!(%Planning.TripParticipant{trip_id: ctx.trip.id, user_id: editor.id})

    Req.Test.stub(PhotoDownload, fn conn ->
      Repo.delete!(participant)
      Plug.Conn.send_resp(conn, 200, ctx.image)
    end)

    assert {:error, %{code: "forbidden"}} =
             upload(editor, args(ctx.trip, "activity", ctx.activity.id, [file("one")]))

    assert Planning.list_photos(ctx.trip) == []
  end

  test "photo reads are paginated, labeled and filtered by the entity's days", ctx do
    entities = [
      {"activity", ctx.activity},
      {"transfer", transfer_fixture(%{trip_id: ctx.trip.id, day_index: 0})},
      {"accommodation", accommodation_fixture(%{trip_id: ctx.trip.id, start_day: 0, end_day: 1})}
    ]

    for {{type, entity}, index} <- Enum.with_index(entities) do
      assert {:ok, %{photos: [photo]}} =
               upload(ctx.user, args(ctx.trip, type, entity.id, [file(type)]))

      from(photo in Planning.Photo, where: photo.id == ^photo.id)
      |> Repo.update_all(set: [inserted_at: DateTime.add(~U[2026-01-01 00:00:00.000000Z], index)])
    end

    read = %{"trip_id" => ctx.trip.id, "sections" => ["photos"], "limit" => 1}

    assert {:ok, %{photos: %{items: [first], total: 3, next_offset: 1}}} =
             Mcp.call(ctx.user, @scopes, "get_trip", read)

    assert first.entity == %{type: "activity", id: ctx.activity.id, name: "Garden"}

    assert {:ok, %{photos: %{items: [second]}}} =
             Mcp.call(ctx.user, @scopes, "get_trip", Map.put(read, "offset", 1))

    assert second.entity.type == "transfer"
    assert second.entity.name =~ "Berlin → Hamburg"

    assert {:ok, %{photos: %{total: 2}}} =
             Mcp.call(ctx.user, @scopes, "get_trip", Map.put(read, "days", [1]))

    assert {:ok, %{photos: %{total: 0}}} =
             Mcp.call(ctx.user, @scopes, "get_trip", Map.put(read, "days", [2]))
  end

  test "browser photo additions and removals invalidate MCP revisions", ctx do
    args = args(ctx.trip, "activity", ctx.activity.id, [file("one")])
    original = Records.revision(Planning.get_trip!(ctx.trip.id))
    photo = %Plug.Upload{path: "test/e2e/fixtures/rotated.jpg", filename: "photo.jpg"}
    {:ok, photo} = Planning.add_photo(ctx.trip, ctx.user, "activity", ctx.activity.id, photo)
    refute Records.revision(Planning.get_trip!(ctx.trip.id)) == original
    assert {:error, %{code: "revision_conflict"}} = upload(ctx.user, args)
    {:ok, _} = Planning.delete_photo(ctx.trip, ctx.user, photo.id)
    assert Records.revision(Planning.get_trip!(ctx.trip.id)) == original
  end

  defp upload(user, args), do: Mcp.call(user, @scopes, "upload_trip_photos", args)

  defp args(trip, type, id, photos) do
    %{
      "request_id" => Ecto.UUID.generate(),
      "trip_id" => trip.id,
      "expected_revision" => Records.revision(Planning.get_trip!(trip.id)),
      "entity_type" => type,
      "entity_id" => id,
      "photos" => photos
    }
  end

  defp file(id),
    do: %{
      "file_id" => id,
      "download_url" => "https://files.oaiusercontent.com/#{id}",
      "file_name" => "#{id}.jpg",
      "mime_type" => "image/jpeg"
    }

  defp put_env(app, key, value) do
    previous = Application.fetch_env(app, key)
    Application.put_env(app, key, value)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(app, key, value)
        :error -> Application.delete_env(app, key)
      end
    end)
  end
end
