defmodule HamsterTravel.Places.PlaceSuggestion do
  @moduledoc "A provider-neutral candidate returned by place search."

  @enforce_keys [:name, :address]
  defstruct [
    :name,
    :address,
    :address_details,
    :category,
    :importance,
    :distance,
    :lat,
    :lon,
    :provider_id,
    :kind,
    provider: "geoapify"
  ]

  @type t :: %__MODULE__{
          name: String.t(),
          address: String.t(),
          address_details: String.t() | nil,
          category: String.t() | nil,
          importance: float() | nil,
          distance: float() | nil,
          lat: float() | nil,
          lon: float() | nil,
          provider_id: String.t() | nil,
          kind: String.t() | nil,
          provider: String.t()
        }

  @doc "Stable candidate identity, including when a full-query result changes list order."
  @spec key(t()) :: String.t()
  def key(%__MODULE__{} = suggestion) do
    identity =
      suggestion.provider_id ||
        {suggestion.name, suggestion.address, suggestion.lat, suggestion.lon}

    :crypto.hash(:sha256, :erlang.term_to_binary({suggestion.provider, identity}))
    |> Base.url_encode64(padding: false)
  end

  @doc "Merge exact-query and prefix candidates without merging different nearby entities."
  @spec merge([t()], [t()]) :: [t()]
  def merge(full, prefix) do
    (full ++ prefix)
    |> Enum.uniq_by(&key/1)
    |> Enum.with_index()
    |> Enum.sort_by(fn {suggestion, index} ->
      {distant?(suggestion.distance), -(suggestion.importance || 0), index}
    end)
    |> Enum.take(5)
    |> Enum.map(&elem(&1, 0))
  end

  defp distant?(distance), do: is_number(distance) && distance > 50_000

  @doc "Detects a provider name using a script outside the supported display languages."
  @spec needs_name_fallback?(String.t() | nil, String.t()) :: boolean()
  def needs_name_fallback?(name, language) when is_binary(name) do
    unsupported = if language == "ru", do: ~r/[^\p{Latin}\p{Cyrillic}]/u, else: ~r/[^\p{Latin}]/u

    name
    |> String.replace(~r/[^\p{L}]/u, "")
    |> then(&Regex.match?(unsupported, &1))
  end

  def needs_name_fallback?(_, _), do: false

  @spec location_attrs(t(), :place | :address) :: map()
  def location_attrs(%__MODULE__{} = suggestion, mode) do
    precise? = suggestion.kind in ["amenity", "building"] && valid_point?(suggestion)

    %{
      "lat" => if(precise?, do: suggestion.lat),
      "lon" => if(precise?, do: suggestion.lon),
      "location_source" => if(precise?, do: "geoapify_#{mode}"),
      "location_provider_id" => if(precise?, do: suggestion.provider_id),
      "location_attribution" => %{"provider" => "geoapify", "source" => "OpenStreetMap"}
    }
  end

  defp valid_point?(%{lat: lat, lon: lon}),
    do: is_number(lat) && is_number(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
end
