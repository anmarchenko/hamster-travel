defmodule HamsterTravel.Mcp.OAuthTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.McpFixtures

  alias HamsterTravel.Mcp.{Credential, OAuth}

  setup do
    configure_mcp_client()
    %{user: user_fixture()}
  end

  test "codes are bound to client, resource, redirect and S256 verifier and are single-use", %{
    user: user
  } do
    {params, verifier} = authorization_params()
    assert :ok = OAuth.validate_authorization(params)
    {:ok, code} = OAuth.authorize(user, params)

    exchange =
      Map.merge(params, %{
        "grant_type" => "authorization_code",
        "code" => code,
        "code_verifier" => verifier
      })

    for {field, value} <- [
          {"client_id", "wrong-client"},
          {"resource", "https://wrong.example/mcp"},
          {"redirect_uri", "https://wrong.example/callback"},
          {"code_verifier", String.duplicate("x", 43)}
        ] do
      assert {:error, "invalid_grant"} = OAuth.exchange(Map.put(exchange, field, value))
    end

    assert {:ok, tokens} = OAuth.exchange(exchange)
    assert {:error, "invalid_grant"} = OAuth.exchange(exchange)

    assert {:ok, authenticated, ["travel:read", "travel:write"]} =
             OAuth.authenticate(tokens.access_token)

    assert authenticated.id == user.id
    assert [%Credential{token_hash: hashed} | _] = Repo.all(Credential)
    refute hashed == tokens.access_token
    assert :error = OAuth.authenticate(tokens.refresh_token)
    assert :error = OAuth.authenticate("made-up-token")
  end

  test "refresh rotates and revocation invalidates the whole connection", %{user: user} do
    tokens = mcp_token(user)

    params = %{
      "grant_type" => "refresh_token",
      "client_id" => "test-client",
      "resource" => OAuth.resource(),
      "refresh_token" => tokens.refresh_token
    }

    assert {:ok, rotated} = OAuth.exchange(params)
    assert {:error, "invalid_grant"} = OAuth.exchange(params)

    assert {:error, "invalid_grant"} =
             OAuth.exchange(
               Map.merge(
                 params,
                 %{"refresh_token" => rotated.refresh_token, "scope" => "travel:read"}
               )
             )

    assert :ok = OAuth.revoke(rotated.refresh_token, "wrong-client")
    assert {:ok, _, _} = OAuth.authenticate(rotated.access_token)
    assert :ok = OAuth.revoke(rotated.refresh_token, "test-client")
    assert :error = OAuth.authenticate(tokens.access_token)
    assert :error = OAuth.authenticate(rotated.access_token)
  end

  test "expired access tokens and grants fail", %{user: user} do
    tokens = mcp_token(user)
    Repo.update_all(Credential, set: [expires_at: ~U[2000-01-01 00:00:00Z]])
    assert :error = OAuth.authenticate(tokens.access_token)

    assert {:error, "invalid_grant"} =
             OAuth.exchange(%{
               "grant_type" => "refresh_token",
               "client_id" => "test-client",
               "resource" => OAuth.resource(),
               "refresh_token" => tokens.refresh_token
             })
  end

  test "rejects unregistered redirects, invalid scopes and plain PKCE" do
    {params, _verifier} = authorization_params()

    for extra <- [
          %{"redirect_uri" => "https://client.example/callback/other"},
          %{"scope" => "admin"},
          %{"code_challenge_method" => "plain"},
          %{"resource" => "https://wrong.example"},
          %{"client_id" => "unknown"}
        ] do
      assert {:error, "invalid_request"} = OAuth.validate_authorization(Map.merge(params, extra))
    end
  end
end
