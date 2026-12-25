defmodule HamsterTravelWeb.McpTransport do
  @moduledoc "Stateless MCP Streamable HTTP (2025-03-26, 2025-06-18, 2025-11-25), with JSON responses."
  @behaviour Plug
  import Plug.Conn

  alias HamsterTravel.Mcp

  @versions ~w(2025-03-26 2025-06-18 2025-11-25)

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%{request_path: "/mcp"} = conn, _opts) do
    conn =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("x-content-type-options", "nosniff")

    with :ok <- check_origin(conn),
         :ok <- check_version(conn),
         {:ok, user, scopes} <- authenticate(conn) do
      serve(conn, user, scopes)
    else
      {:error, status, message} ->
        respond(conn, status, %{error: message})

      :error ->
        conn
        |> put_resp_header("www-authenticate", challenge())
        |> respond(401, %{error: "unauthorized"})
    end
    |> halt()
  end

  def call(conn, _opts), do: conn

  defp serve(%{method: "POST"} = conn, user, scopes) do
    conn =
      Plug.Parsers.call(
        conn,
        Plug.Parsers.init(parsers: [:json], json_decoder: Jason, length: 1_000_000)
      )

    rpc(conn, conn.body_params, user, scopes)
  rescue
    Plug.Parsers.ParseError -> respond(conn, 400, rpc_error(nil, -32_700, "Parse error"))
    Plug.Parsers.RequestTooLargeError -> respond(conn, 413, %{error: "Request body exceeds 1 MB"})
    Plug.Parsers.UnsupportedMediaTypeError -> respond(conn, 415, %{error: "Use application/json"})
  end

  defp serve(conn, _user, _scopes),
    do: conn |> put_resp_header("allow", "POST") |> send_resp(405, "")

  defp rpc(conn, %{"jsonrpc" => "2.0", "method" => method, "id" => id} = request, user, scopes)
       when is_binary(method) and (is_integer(id) or is_binary(id)) do
    case dispatch(method, request["params"] || %{}, user, scopes) do
      {:ok, result} -> respond(conn, 200, %{jsonrpc: "2.0", id: id, result: result})
      {:error, code, message} -> respond(conn, 200, rpc_error(id, code, message))
    end
  end

  defp rpc(conn, %{"jsonrpc" => "2.0", "method" => method} = request, _user, _scopes)
       when is_binary(method) and not is_map_key(request, "id"), do: send_resp(conn, 202, "")

  defp rpc(conn, _request, _user, _scopes),
    do: respond(conn, 400, rpc_error(nil, -32_600, "Invalid Request"))

  defp dispatch("initialize", %{"protocolVersion" => version}, _user, _scopes) do
    {:ok,
     %{
       protocolVersion: if(version in @versions, do: version, else: List.last(@versions)),
       capabilities: %{tools: %{listChanged: false}},
       serverInfo: %{name: "hamster-travel", version: "1.0.0"},
       instructions: Mcp.instructions()
     }}
  end

  defp dispatch("ping", %{}, _user, _scopes), do: {:ok, %{}}
  defp dispatch("tools/list", %{}, _user, _scopes), do: {:ok, %{tools: Mcp.tools()}}

  defp dispatch("tools/call", %{"name" => name} = params, user, scopes) when is_binary(name) do
    if Enum.any?(Mcp.tools(), &(&1["name"] == name)) do
      call_tool(user, scopes, name, params["arguments"] || %{})
    else
      {:error, -32_602, "Unknown tool"}
    end
  end

  defp dispatch(method, _params, _user, _scopes)
       when method in ~w(initialize ping tools/list tools/call),
       do: {:error, -32_602, "Invalid params"}

  defp dispatch(_method, _params, _user, _scopes), do: {:error, -32_601, "Method not found"}

  defp call_tool(user, scopes, name, args) do
    case Mcp.call(user, scopes, name, args) do
      {:ok, result} -> {:ok, %{content: [%{type: "text", text: Jason.encode!(result)}]}}
      {:error, error} -> tool_error(error)
    end
  end

  defp tool_error(%{code: "insufficient_scope"} = error) do
    {:ok,
     %{
       isError: true,
       content: [%{type: "text", text: Jason.encode!(error)}],
       _meta: %{"mcp/www_authenticate" => [challenge()]}
     }}
  end

  defp tool_error(error),
    do: {:ok, %{isError: true, content: [%{type: "text", text: Jason.encode!(error)}]}}

  defp authenticate(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> Mcp.oauth_authenticate(token)
      _ -> :error
    end
  end

  defp check_origin(conn) do
    allowed =
      Application.get_env(:hamster_travel, :mcp_origins, [
        HamsterTravelWeb.Endpoint.url(),
        "https://chatgpt.com",
        "https://chat.openai.com"
      ])

    case get_req_header(conn, "origin") do
      [] -> :ok
      [origin] -> if origin in allowed, do: :ok, else: {:error, 403, "Origin is not allowed"}
      _ -> {:error, 403, "Invalid Origin"}
    end
  end

  defp check_version(conn) do
    case get_req_header(conn, "mcp-protocol-version") do
      [] ->
        :ok

      [version] ->
        if version in @versions, do: :ok, else: {:error, 400, "Unsupported protocol version"}

      _ ->
        {:error, 400, "Invalid protocol version"}
    end
  end

  defp challenge do
    metadata = HamsterTravelWeb.Endpoint.url() <> "/.well-known/oauth-protected-resource"
    ~s(Bearer resource_metadata="#{metadata}", scope="travel:read travel:write")
  end

  defp rpc_error(id, code, message),
    do: %{jsonrpc: "2.0", id: id, error: %{code: code, message: message}}

  defp respond(conn, status, data),
    do:
      conn |> put_resp_content_type("application/json") |> send_resp(status, Jason.encode!(data))
end
