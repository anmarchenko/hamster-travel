defmodule HamsterTravel.McpFixtures do
  use Boundary, top_level?: true, check: [in: false, out: false]
  @moduledoc false
  alias HamsterTravel.Mcp.OAuth

  def configure_mcp_client do
    previous = Application.get_env(:hamster_travel, :mcp_clients)

    Application.put_env(:hamster_travel, :mcp_clients, %{
      "test-client" => %{name: "Test Planner", redirect_uris: ["https://client.example/callback"]}
    })

    ExUnit.Callbacks.on_exit(fn ->
      Application.put_env(:hamster_travel, :mcp_clients, previous)
    end)
  end

  def authorization_params(scope \\ "travel:read travel:write") do
    verifier = String.duplicate("v", 43)
    challenge = :crypto.hash(:sha256, verifier) |> Base.url_encode64(padding: false)

    {%{
       "client_id" => "test-client",
       "redirect_uri" => "https://client.example/callback",
       "response_type" => "code",
       "resource" => OAuth.resource(),
       "scope" => scope,
       "code_challenge_method" => "S256",
       "code_challenge" => challenge,
       "state" => "opaque-state"
     }, verifier}
  end

  def mcp_token(user, scope \\ "travel:read travel:write") do
    {params, verifier} = authorization_params(scope)
    {:ok, code} = OAuth.authorize(user, params)

    {:ok, tokens} =
      OAuth.exchange(
        Map.merge(params, %{
          "grant_type" => "authorization_code",
          "code" => code,
          "code_verifier" => verifier
        })
      )

    tokens
  end
end
