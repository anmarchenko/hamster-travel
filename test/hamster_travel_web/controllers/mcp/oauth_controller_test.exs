defmodule HamsterTravelWeb.Mcp.OAuthControllerTest do
  use HamsterTravelWeb.ConnCase

  import HamsterTravel.McpFixtures

  alias HamsterTravel.Mcp.OAuth

  setup :register_and_log_in_user

  setup do
    configure_mcp_client()
    :ok
  end

  test "login is required and preserves the authorization request" do
    {params, _} = authorization_params()
    conn = build_conn() |> get("/oauth/authorize", params)
    assert redirected_to(conn) == "/users/log_in"
    assert get_session(conn, :user_return_to) =~ "/oauth/authorize?"
  end

  test "consent binds the signed request to the logged-in user", %{conn: conn, user: user} do
    {params, verifier} = authorization_params()
    page = get(conn, "/oauth/authorize", params)
    html = html_response(page, 200)
    assert html =~ "Test Planner"
    assert html =~ "consent"

    consent =
      Phoenix.Token.sign(HamsterTravelWeb.Endpoint, "mcp-consent", %{
        user_id: user.id,
        params: params
      })

    approved =
      conn
      |> post("/oauth/authorize", %{"consent" => consent, "decision" => "allow"})

    redirect = redirected_to(approved) |> URI.parse()
    assert redirect.host == "client.example"
    query = URI.decode_query(redirect.query)
    assert query["state"] == "opaque-state"
    assert query["iss"] == HamsterTravelWeb.Endpoint.url()

    token =
      build_conn()
      |> post(
        "/oauth/token",
        Map.merge(params, %{
          "grant_type" => "authorization_code",
          "code" => query["code"],
          "code_verifier" => verifier
        })
      )

    tokens = json_response(token, 200)
    assert get_resp_header(token, "cache-control") == ["no-store"]
    assert {:ok, _, _} = OAuth.authenticate(tokens["access_token"])

    revoked =
      build_conn()
      |> post("/oauth/revoke", %{"token" => tokens["refresh_token"], "client_id" => "test-client"})

    assert response(revoked, 200) == ""
    assert :error = OAuth.authenticate(tokens["access_token"])
  end

  test "denial redirects safely and invalid consent cannot mint a code", %{conn: conn, user: user} do
    {params, _} = authorization_params()

    signed =
      Phoenix.Token.sign(HamsterTravelWeb.Endpoint, "mcp-consent", %{
        user_id: user.id,
        params: params
      })

    denied = post(conn, "/oauth/authorize", %{"consent" => signed, "decision" => "deny"})
    query = denied |> redirected_to() |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    assert query["error"] == "access_denied"
    assert query["iss"] == HamsterTravelWeb.Endpoint.url()

    bad =
      conn
      |> post("/oauth/authorize", %{"consent" => signed <> "tampered", "decision" => "allow"})

    assert json_response(bad, 400)["error"] == "invalid_request"

    bad_redirect =
      conn
      |> get("/oauth/authorize", Map.put(params, "redirect_uri", "https://evil.example"))

    assert json_response(bad_redirect, 400)["error"] == "invalid_request"
  end
end
