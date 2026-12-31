defmodule HamsterTravel.Mcp.JournalsTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.{Mcp, Planning, Social}
  alias HamsterTravel.Mcp.PhotoDownload

  @scopes ~w(travel:read travel:write)

  setup do
    user = user_fixture()
    trip = trip_fixture(user, %{status: Planning.Trip.finished()})
    {:ok, journal} = read(user, trip)
    %{user: user, trip: trip, journal: journal}
  end

  test "serves the authoring skill and supports previews, retries and incremental updates", ctx do
    assert {:ok, %{skill: skill}} = call(ctx, "get_journal_skill", %{})
    assert skill =~ "upload_journal_illustration"
    assert skill =~ "save_journal"
    assert Mcp.instructions() =~ "get_journal_skill"
    day = %{"day_index" => 1, "title" => %{"en" => "Along the river"}, "link" => "ibis"}
    discovery = %{"day_index" => 1, "key" => "ibis", "title" => %{"en" => "Ibis"}}
    args = changes(ctx, %{"days" => [day], "discoveries" => [discovery]})
    assert {:ok, %{dry_run: true}} = call(ctx, "save_journal", Map.put(args, "dry_run", true))
    assert {:ok, %{document: %{}} = initial} = read(ctx.user, ctx.trip)
    assert initial == ctx.journal
    assert {:ok, %{revision: rev}} = call(ctx, "save_journal", args)
    assert {:ok, _} = call(ctx, "save_journal", args)

    assert {:error, %{code: "revision_conflict"}} =
             call(ctx, "save_journal", changes(ctx, %{"title" => nil}))

    {:ok, latest} = read(ctx.user, ctx.trip)
    assert rev == latest.revision
    ctx = %{ctx | journal: latest}

    assert {:error, %{code: "invalid_arguments"}} =
             call(ctx, "save_journal", changes(ctx, %{"remove_discoveries" => ["ibis"]}))

    assert {:ok, _} = call(ctx, "save_journal", changes(ctx, %{"title" => %{"en" => "South"}}))

    assert {:ok, %{document: %{"days" => [^day], "discoveries" => [^discovery]}}} =
             read(ctx.user, ctx.trip)
  end

  test "only participants access finished journals and each reads only their own memories", ctx do
    friend = user_fixture()
    Social.add_friends(ctx.user.id, friend.id)
    assert {:error, %{code: "not_found"}} = read(friend, ctx.trip)
    assert {:error, %{code: "not_found"}} = read(ctx.user, trip_fixture(ctx.user, %{}))
    args = changes(ctx, %{"memories" => [%{"day_index" => 0, "body" => "Just mine"}]})

    assert {:error, %{code: "insufficient_scope"}} =
             Mcp.call(ctx.user, ["travel:read"], "save_journal", args)

    assert {:error, %{code: "not_found"}} = call(%{ctx | user: friend}, "save_journal", args)
    {:ok, _} = Planning.add_trip_participant(ctx.trip, ctx.user, friend.id)
    assert {:ok, _} = call(ctx, "save_journal", args)
    assert {:ok, shared} = read(ctx.user, ctx.trip)
    refute Map.has_key?(shared, :memories)
    assert {:ok, %{memories: []}} = read(friend, ctx.trip, true)
    assert {:ok, %{memories: [%{body: "Just mine"}]}} = read(ctx.user, ctx.trip, true)
    assert :ok = Planning.write_journal_entry(ctx.user, ctx.trip.id, 0, "Changed in browser")

    assert {:error, %{code: "revision_conflict"}} =
             call(ctx, "save_journal", changes(%{ctx | journal: shared}, %{"title" => nil}))
  end

  test "bad references, duplicate keys, unsafe sources and invalid days leave no partial writes",
       ctx do
    for invalid <- [
          %{"cover" => "absent"},
          %{"days" => [%{"day_index" => 0}, %{"day_index" => 0}]},
          %{"days" => [%{"day_index" => 0, "source" => "javascript:alert(1)"}]},
          %{
            "memories" => [
              %{"day_index" => 0, "body" => "first"},
              %{"day_index" => 29, "body" => "last"}
            ]
          }
        ] do
      assert {:error, %{code: "invalid_arguments"}} =
               call(ctx, "save_journal", changes(ctx, invalid))

      assert {:ok, ctx.journal} == read(ctx.user, ctx.trip)
    end
  end

  test "illustrations convert to WebP, support attachment replacement and respect references",
       ctx do
    root = Path.join(System.tmp_dir!(), "journal-#{Ecto.UUID.generate()}")
    on_exit(fn -> File.rm_rf!(root) end)
    put_env(:waffle, :storage_dir_prefix, root)
    put_env(:hamster_travel, :mcp_photo_req_options, plug: {Req.Test, PhotoDownload})
    image = File.read!("test/e2e/fixtures/rotated.jpg")

    Req.Test.stub(PhotoDownload, fn conn ->
      conn |> Plug.Conn.put_resp_content_type("image/jpeg") |> Plug.Conn.send_resp(200, image)
    end)

    name = "upload_journal_illustration"
    args = Map.merge(base(ctx), %{"name" => "boat", "image_base64" => Base.encode64(image)})
    assert {:error, _} = call(ctx, name, %{args | "image_base64" => "bad"})
    assert {:ok, %{dry_run: true}} = call(ctx, name, Map.put(args, "dry_run", true))
    assert [] == Path.wildcard(root <> "/**/*.webp")
    assert {:ok, %{illustrations_count: 1}} = call(ctx, name, args)
    assert {:ok, _} = call(ctx, name, args)
    [file] = Path.wildcard(root <> "/**/*.webp")
    assert <<"RIFF", _::32, "WEBP", _::binary>> = File.read!(file)
    {:ok, saved} = read(ctx.user, ctx.trip)
    assert saved.illustrations["boat"] =~ "art.webp"
    ctx = %{ctx | journal: saved}
    assert {:ok, _} = call(ctx, "save_journal", changes(ctx, %{"cover" => "boat"}))
    {:ok, latest} = read(ctx.user, ctx.trip)
    ctx = %{ctx | journal: latest}

    assert {:error, _} =
             call(ctx, "save_journal", changes(ctx, %{"remove_illustrations" => ["boat"]}))

    file = %{
      "file_id" => "boat",
      "download_url" => "https://files.oaiusercontent.com/boat",
      "file_name" => "boat.jpg",
      "mime_type" => "image/jpeg"
    }

    assert {:ok, _} =
             call(ctx, name, Map.merge(base(ctx), %{"files" => [file], "name" => "boat"}))

    {:ok, changed} = read(ctx.user, ctx.trip)
    assert changed.document == latest.document
    refute changed.illustrations == latest.illustrations
  end

  defp call(ctx, name, args), do: Mcp.call(ctx.user, @scopes, name, args)

  defp read(user, trip, private \\ false),
    do:
      Mcp.call(user, @scopes, "get_journal", %{
        "trip_id" => trip.id,
        "include_memories" => private
      })

  defp base(ctx),
    do: %{
      "trip_id" => ctx.trip.id,
      "expected_revision" => ctx.journal.revision,
      "request_id" => Ecto.UUID.generate()
    }

  defp changes(ctx, edits), do: Map.put(base(ctx), "changes", edits)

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
