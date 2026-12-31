defmodule HamsterTravelWeb.Mcp.TransportTest do
  use HamsterTravelWeb.ConnCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.McpFixtures

  alias HamsterTravel.Planning

  setup do
    configure_mcp_client()
    user = user_fixture()
    %{user: user, tokens: mcp_token(user)}
  end

  defp rpc(tokens, method, params \\ %{}) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> tokens.access_token)
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json, text/event-stream")
    |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  test "OAuth challenge and discovery are available before authentication", %{conn: conn} do
    denied = post(conn, "/mcp", %{})
    assert json_response(denied, 401)["error"] == "unauthorized"
    assert [challenge] = get_resp_header(denied, "www-authenticate")
    assert challenge =~ "resource_metadata="
    resource = build_conn() |> get("/.well-known/oauth-protected-resource") |> json_response(200)
    assert resource["resource"] =~ "/mcp"

    metadata =
      build_conn() |> get("/.well-known/oauth-authorization-server") |> json_response(200)

    assert metadata["code_challenge_methods_supported"] == ["S256"]
    assert metadata["token_endpoint_auth_methods_supported"] == ["none"]
  end

  test "initialization, tool discovery, execution and compact result framing", %{tokens: tokens} do
    initialized =
      rpc(tokens, "initialize", %{"protocolVersion" => "2025-11-25"}) |> json_response(200)

    assert initialized["result"]["protocolVersion"] == "2025-11-25"
    assert initialized["result"]["capabilities"]["tools"] == %{"listChanged" => false}
    assert initialized["result"]["instructions"] =~ "accept and return Markdown"
    assert initialized["result"]["instructions"] =~ "- [ ] / - [x] todos"
    refute initialized["result"]["instructions"] =~ "provider_id"
    refute initialized["result"]["instructions"] =~ "Geoapify"
    tools = rpc(tokens, "tools/list") |> json_response(200)
    assert length(tools["result"]["tools"]) == 12
    assert Enum.any?(tools["result"]["tools"], &(&1["name"] == "get_journal_skill"))
    assert Enum.any?(tools["result"]["tools"], &(&1["name"] == "search_places"))

    result =
      rpc(tokens, "tools/call", %{
        "name" => "create_trip",
        "arguments" => %{
          "request_id" => "transport-create",
          "trip" => %{"name" => "From ChatGPT"},
          "items" => [
            %{
              "type" => "activity",
              "data" => %{
                "name" => "Park",
                "day_index" => 0,
                "location" => %{
                  "lat" => 48.86,
                  "lon" => 2.33
                }
              }
            }
          ]
        }
      })
      |> json_response(200)

    assert [%{"type" => "text", "text" => text}] = result["result"]["content"]
    saved = Jason.decode!(text)
    assert Planning.get_trip!(saved["trip_id"]).name == "From ChatGPT"
    location = hd(Planning.get_trip!(saved["trip_id"]).activities).location
    assert location.lat == 48.86
    assert location.location_source == :manual
    refute Map.has_key?(result["result"], "structuredContent")
    refute text =~ "author_id"
  end

  test "the authenticated client can fetch the complete journal skill", %{tokens: tokens} do
    response =
      rpc(tokens, "tools/call", %{"name" => "get_journal_skill", "arguments" => %{}})
      |> json_response(200)

    assert [%{"type" => "text", "text" => text}] = response["result"]["content"]

    assert Jason.decode!(text)["skill"] ==
             File.read!("priv/skills/hamster-travel-journal/SKILL.md")
  end

  test "read-only credentials cannot mutate and include an OAuth scope challenge", %{user: user} do
    tokens = mcp_token(user, "travel:read")

    response =
      rpc(tokens, "tools/call", %{"name" => "create_trip", "arguments" => %{}})
      |> json_response(200)

    assert response["result"]["isError"]
    assert [_] = response["result"]["_meta"]["mcp/www_authenticate"]

    assert rpc(tokens, "tools/call", %{"name" => "search_trips"})
           |> json_response(200)
           |> get_in(["result", "content"])
  end

  test "file attachments upload through JSON-RPC and return saved photo metadata", %{
    user: user,
    tokens: tokens
  } do
    root = Path.join(System.tmp_dir!(), "mcp-transport-photos-#{Ecto.UUID.generate()}")
    on_exit(fn -> File.rm_rf!(root) end)

    for {app, key, value} <- [
          {:waffle, :storage_dir_prefix, root},
          {:hamster_travel, :mcp_photo_req_options,
           [plug: {Req.Test, HamsterTravel.Mcp.PhotoDownload}]}
        ] do
      previous = Application.fetch_env(app, key)
      Application.put_env(app, key, value)

      on_exit(fn ->
        case previous do
          {:ok, value} -> Application.put_env(app, key, value)
          :error -> Application.delete_env(app, key)
        end
      end)
    end

    Req.Test.stub(HamsterTravel.Mcp.PhotoDownload, fn conn ->
      Plug.Conn.send_resp(conn, 200, File.read!("test/e2e/fixtures/rotated.jpg"))
    end)

    trip = HamsterTravel.PlanningFixtures.trip_fixture(user, %{})
    activity = HamsterTravel.PlanningFixtures.activity_fixture(%{trip_id: trip.id})

    response =
      rpc(tokens, "tools/call", %{
        "name" => "upload_trip_photos",
        "arguments" => %{
          "request_id" => "transport-photo",
          "trip_id" => trip.id,
          "expected_revision" => HamsterTravel.Mcp.Records.revision(Planning.get_trip!(trip.id)),
          "entity_type" => "activity",
          "entity_id" => activity.id,
          "photos" => [
            %{
              "file_id" => "file-activity-photo",
              "download_url" => "https://files.oaiusercontent.com/photo?token=temporary",
              "file_name" => "activity.jpg"
            }
          ]
        }
      })
      |> json_response(200)

    refute response["result"]["isError"]
    assert [%{"type" => "text", "text" => text}] = response["result"]["content"]
    result = Jason.decode!(text)

    assert [%{"file_name" => "activity.jpg", "entity" => %{"type" => "activity", "id" => id}}] =
             result["photos"]

    assert id == activity.id
    assert length(Planning.list_photos(trip)) == 1
    refute text =~ "download_url"
    refute text =~ "token=temporary"
  end

  test "valid notifications return 202 and non-POST transports return 405", %{tokens: tokens} do
    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer " <> tokens.access_token)
      |> put_req_header("content-type", "application/json")
      |> post("/mcp", Jason.encode!(%{jsonrpc: "2.0", method: "notifications/initialized"}))

    assert response(conn, 202) == ""

    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer " <> tokens.access_token)
      |> get("/mcp")

    assert response(conn, 405) == ""
  end

  test "invalid JSON, batches, origins and versions cannot execute tools", %{tokens: tokens} do
    base = fn ->
      build_conn()
      |> put_req_header("authorization", "Bearer " <> tokens.access_token)
      |> put_req_header("content-type", "application/json")
    end

    malformed = base.() |> post("/mcp", "{") |> json_response(400)
    assert malformed["error"]["code"] == -32_700
    batch = base.() |> post("/mcp", "[]") |> json_response(400)
    assert batch["error"]["code"] == -32_600

    assert base.()
           |> put_req_header("origin", "https://evil.example")
           |> post("/mcp", "{}")
           |> response(403)

    assert base.()
           |> put_req_header("mcp-protocol-version", "unsupported")
           |> post("/mcp", "{}")
           |> response(400)

    unknown = rpc(tokens, "missing/method") |> json_response(200)
    assert unknown["error"]["code"] == -32_601
  end

  test "tool validation errors return isError", %{tokens: tokens} do
    response =
      rpc(tokens, "tools/call", %{"name" => "get_trip", "arguments" => %{"unexpected" => true}})
      |> json_response(200)

    assert response["result"]["isError"]
  end
end
