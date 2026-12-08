defmodule HamsterTravel.Mcp.OAuth do
  @moduledoc "OAuth authorization codes with S256 PKCE and rotating, audience-bound opaque tokens."
  import Ecto.Query

  alias HamsterTravel.Accounts
  alias HamsterTravel.Mcp.Credential
  alias HamsterTravel.Repo

  @scopes ~w(travel:read travel:write)

  @spec resource() :: String.t()
  def resource, do: HamsterTravel.Utilities.public_url() <> "/mcp"

  @spec scopes() :: [String.t()]
  def scopes, do: @scopes

  @spec client(String.t()) :: map() | nil
  def client(id), do: Application.get_env(:hamster_travel, :mcp_clients, %{})[id]

  @spec validate_authorization(map()) :: :ok | {:error, String.t()}
  def validate_authorization(params) do
    with %{} = client <- client(params["client_id"]),
         true <- params["redirect_uri"] in client.redirect_uris,
         true <- params["response_type"] == "code",
         true <- params["resource"] == resource(),
         true <- params["code_challenge_method"] == "S256",
         true <- is_binary(params["code_challenge"]),
         true <- Regex.match?(~r/^[A-Za-z0-9_-]{43}$/, params["code_challenge"]),
         true <- valid_scope?(params["scope"]) do
      :ok
    else
      _ -> {:error, "invalid_request"}
    end
  end

  @spec authorize(Accounts.User.t(), map()) :: {:ok, String.t()} | {:error, String.t()}
  def authorize(user, params) do
    with :ok <- validate_authorization(params) do
      {code, credential} = build_credential(user.id, params, "code", 300)

      Repo.insert!(%{
        credential
        | redirect_uri: params["redirect_uri"],
          challenge: params["code_challenge"]
      })

      {:ok, code}
    end
  end

  @spec exchange(map()) :: {:ok, map()} | {:error, String.t()}
  def exchange(%{"grant_type" => grant} = params)
      when grant in ["authorization_code", "refresh_token"] do
    kind = if grant == "authorization_code", do: "code", else: "refresh"
    token = if kind == "code", do: params["code"], else: params["refresh_token"]

    Repo.transaction(fn ->
      credential =
        Repo.one(from c in Credential, where: c.token_hash == ^hash(token), lock: "FOR UPDATE")

      if valid_exchange?(credential, kind, params) do
        Repo.delete!(credential)
        issue_tokens(credential)
      else
        Repo.rollback("invalid_grant")
      end
    end)
  end

  def exchange(_params), do: {:error, "unsupported_grant_type"}

  @spec authenticate(String.t()) :: {:ok, Accounts.User.t(), [String.t()]} | :error
  def authenticate(token) when is_binary(token) do
    case Repo.get(Credential, hash(token)) do
      %Credential{kind: "access"} = credential -> authenticate_credential(credential)
      _ -> :error
    end
  end

  @spec revoke(String.t(), String.t()) :: :ok
  def revoke(token, client_id) do
    case Repo.get(Credential, hash(token)) do
      %Credential{client_id: ^client_id, family_id: family_id} ->
        Repo.delete_all(from c in Credential, where: c.family_id == ^family_id)

      _ ->
        :ok
    end

    :ok
  end

  defp authenticate_credential(credential) do
    if active?(credential) and credential.resource == resource() and client(credential.client_id) do
      {:ok, Accounts.get_user!(credential.user_id), String.split(credential.scope)}
    else
      :error
    end
  end

  defp valid_exchange?(%Credential{} = credential, kind, params) do
    credential.kind == kind and active?(credential) and
      credential.client_id == params["client_id"] and client(credential.client_id) != nil and
      credential.resource == params["resource"] and credential.resource == resource() and
      exchange_binding?(credential, kind, params)
  end

  defp valid_exchange?(_credential, _kind, _params), do: false

  defp exchange_binding?(credential, "code", params) do
    verifier = params["code_verifier"]

    credential.redirect_uri == params["redirect_uri"] and is_binary(verifier) and
      Regex.match?(~r/^[A-Za-z0-9._~-]{43,128}$/, verifier) and
      Plug.Crypto.secure_compare(
        credential.challenge,
        Base.url_encode64(hash(verifier), padding: false)
      )
  end

  defp exchange_binding?(credential, "refresh", params) do
    is_nil(params["scope"]) or params["scope"] == credential.scope
  end

  defp issue_tokens(credential) do
    params = %{
      "client_id" => credential.client_id,
      "resource" => credential.resource,
      "scope" => credential.scope
    }

    {access, access_record} =
      build_credential(credential.user_id, params, "access", 3_600, credential.family_id)

    {refresh, refresh_record} =
      build_credential(credential.user_id, params, "refresh", 2_592_000, credential.family_id)

    Repo.insert!(access_record)
    Repo.insert!(refresh_record)

    %{
      access_token: access,
      token_type: "Bearer",
      expires_in: 3_600,
      refresh_token: refresh,
      scope: credential.scope
    }
  end

  defp build_credential(user_id, params, kind, ttl, family_id \\ Ecto.UUID.generate()) do
    token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    {token,
     %Credential{
       token_hash: hash(token),
       kind: kind,
       user_id: user_id,
       client_id: params["client_id"],
       resource: params["resource"],
       scope: params["scope"],
       family_id: family_id,
       expires_at: DateTime.add(DateTime.utc_now(:second), ttl)
     }}
  end

  defp valid_scope?(scope) when is_binary(scope) do
    values = String.split(scope)
    values != [] and Enum.all?(values, &(&1 in @scopes))
  end

  defp valid_scope?(_scope), do: false
  defp active?(credential), do: DateTime.compare(credential.expires_at, DateTime.utc_now()) == :gt
  defp hash(value) when is_binary(value), do: :crypto.hash(:sha256, value)
  defp hash(_value), do: <<>>
end
