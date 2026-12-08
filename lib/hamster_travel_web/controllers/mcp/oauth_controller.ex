defmodule HamsterTravelWeb.Mcp.OAuthController do
  use HamsterTravelWeb, :controller

  alias HamsterTravel.Mcp

  plug :put_view, html: HamsterTravelWeb.Mcp.OAuthHTML

  def resource(conn, _params) do
    json(conn, %{
      resource: Mcp.oauth_resource(),
      authorization_servers: [base_url()],
      scopes_supported: Mcp.oauth_scopes()
    })
  end

  def metadata(conn, _params) do
    json(conn, %{
      issuer: base_url(),
      authorization_endpoint: base_url() <> "/oauth/authorize",
      token_endpoint: base_url() <> "/oauth/token",
      revocation_endpoint: base_url() <> "/oauth/revoke",
      response_types_supported: ["code"],
      grant_types_supported: ["authorization_code", "refresh_token"],
      code_challenge_methods_supported: ["S256"],
      token_endpoint_auth_methods_supported: ["none"],
      scopes_supported: Mcp.oauth_scopes(),
      authorization_response_iss_parameter_supported: true
    })
  end

  def authorize(conn, params) do
    case Mcp.oauth_validate_authorization(params) do
      :ok ->
        consent =
          Phoenix.Token.sign(HamsterTravelWeb.Endpoint, "mcp-consent", %{
            user_id: conn.assigns.current_user.id,
            params: params
          })

        render(conn, :consent,
          client: Mcp.oauth_client(params["client_id"]),
          scope: params["scope"],
          consent: consent
        )

      {:error, error} ->
        oauth_error(conn, error)
    end
  end

  def approve(conn, %{"consent" => consent} = params) do
    user = conn.assigns.current_user

    with {:ok, %{user_id: user_id, params: request}} <-
           Phoenix.Token.verify(HamsterTravelWeb.Endpoint, "mcp-consent", consent, max_age: 600),
         true <- user_id == user.id,
         :ok <- Mcp.oauth_validate_authorization(request) do
      response =
        case params["decision"] do
          "allow" ->
            {:ok, code} = Mcp.oauth_authorize(user, request)
            %{"code" => code}

          _ ->
            %{"error" => "access_denied"}
        end

      redirect(conn, external: callback(request, response))
    else
      _ -> oauth_error(conn, "invalid_request")
    end
  end

  def approve(conn, _params), do: oauth_error(conn, "invalid_request")

  def token(conn, params) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("pragma", "no-cache")

    case Mcp.oauth_exchange(params) do
      {:ok, result} -> json(conn, result)
      {:error, error} -> oauth_error(conn, error)
    end
  end

  def revoke(conn, params) do
    Mcp.oauth_revoke(params["token"], params["client_id"])
    send_resp(conn, 200, "")
  end

  defp callback(request, response) do
    uri = URI.parse(request["redirect_uri"])
    query = URI.decode_query(uri.query || "")
    values = Map.merge(response, %{"state" => request["state"] || "", "iss" => base_url()})
    URI.to_string(%{uri | query: URI.encode_query(Map.merge(query, values))})
  end

  defp oauth_error(conn, error), do: conn |> put_status(:bad_request) |> json(%{error: error})
  defp base_url, do: HamsterTravelWeb.Endpoint.url()
end
