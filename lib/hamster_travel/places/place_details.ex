defmodule HamsterTravel.Places.PlaceDetails do
  @moduledoc "Optional information about a selected place."

  defstruct [
    :name,
    :address,
    :provider_id,
    :website,
    :opening_hours,
    :wikipedia,
    :wikidata,
    :introduction,
    :wikipedia_url,
    aliases: []
  ]

  @type t :: %__MODULE__{
          name: String.t() | nil,
          address: String.t() | nil,
          provider_id: String.t() | nil,
          aliases: [String.t()],
          website: String.t() | nil,
          opening_hours: String.t() | nil,
          wikipedia: String.t() | nil,
          wikidata: String.t() | nil,
          introduction: String.t() | nil,
          wikipedia_url: String.t() | nil
        }

  @doc "Accepts public HTTP website links."
  @spec website_url(term()) :: String.t() | nil
  def website_url(value) when is_binary(value) do
    value = String.trim(value)

    case URI.parse(value) do
      %URI{scheme: scheme, host: host, userinfo: nil}
      when scheme in ["https", "http"] and is_binary(host) and host != "" ->
        value

      _ ->
        nil
    end
  end

  def website_url(_), do: nil
end
