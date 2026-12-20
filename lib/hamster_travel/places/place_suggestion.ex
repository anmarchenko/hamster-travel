defmodule HamsterTravel.Places.PlaceSuggestion do
  @moduledoc "A provider-neutral candidate returned by place search."

  @enforce_keys [:name, :address]
  defstruct [
    :name,
    :address,
    :address_details,
    :category,
    :importance,
    :confidence,
    :language,
    :distance,
    :lat,
    :lon,
    :provider_id,
    :kind,
    provider: "geoapify",
    aliases: [],
    airport_codes: []
  ]

  @type t :: %__MODULE__{
          name: String.t(),
          address: String.t(),
          address_details: String.t() | nil,
          category: String.t() | nil,
          importance: float() | nil,
          confidence: float() | nil,
          language: String.t() | nil,
          distance: float() | nil,
          lat: float() | nil,
          lon: float() | nil,
          provider_id: String.t() | nil,
          kind: String.t() | nil,
          provider: String.t(),
          aliases: [String.t()],
          airport_codes: [String.t()]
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

  @doc "Prefixes selected airport names with their verified IATA code, falling back to ICAO."
  @spec selected_name(t(), atom()) :: String.t()
  def selected_name(suggestion, :airport) do
    code =
      Enum.find(suggestion.airport_codes, &(String.length(&1) == 3)) ||
        List.first(suggestion.airport_codes)

    if code && !Regex.match?(~r/^#{code}\b/i, suggestion.name),
      do: "#{code} — #{suggestion.name}",
      else: suggestion.name
  end

  def selected_name(suggestion, _purpose), do: suggestion.name

  @doc "Merge exact-query and prefix candidates without merging different nearby entities."
  @spec merge([t()], [t()], atom()) :: [t()]
  def merge(full, prefix, purpose \\ :activity),
    do: HamsterTravel.Places.SearchRanking.merge(full, prefix, purpose)

  @doc "Ranks a query's combined candidates with the policy for its search purpose."
  @spec merge([t()], [t()], atom(), keyword()) :: [t()]
  def merge(full, prefix, purpose, options) do
    case options[:query] do
      query when is_binary(query) and query != "" ->
        HamsterTravel.Places.SearchRanking.rank(full ++ prefix, purpose, options)

      _ ->
        merge(full, prefix, purpose)
    end
  end

  @doc "Filters accommodation and transport locations from activity suggestions."
  @spec activity_place?(t()) :: boolean()
  def activity_place?(suggestion),
    do: HamsterTravel.Places.ActivitySearch.allowed?(suggestion, :activity)

  @doc "Selects place categories appropriate to the form's search purpose."
  @spec allowed_for?(t(), atom()) :: boolean()
  def allowed_for?(suggestion, purpose),
    do: HamsterTravel.Places.SearchPolicy.for_purpose(purpose).allowed?(suggestion, purpose)

  @doc "Detects a provider name using a script outside the supported display languages."
  @spec needs_name_fallback?(String.t() | nil, String.t()) :: boolean()
  def needs_name_fallback?(name, language) when is_binary(name) do
    unsupported = if language == "ru", do: ~r/[^\p{Latin}\p{Cyrillic}]/u, else: ~r/[^\p{Latin}]/u

    name
    |> String.replace(~r/[^\p{L}]/u, "")
    |> then(&Regex.match?(unsupported, &1))
  end

  def needs_name_fallback?(_, _), do: false

  @doc "Keeps translated address components readable in the application's display languages."
  @spec readable_address(String.t(), String.t()) :: String.t()
  def readable_address(address, language) do
    address
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(needs_name_fallback?(&1, language) || &1 == ""))
    |> Enum.join(", ")
  end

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

  @doc "Checks whether both optional coordinates form a valid point."
  @spec valid_point?(t()) :: boolean()
  def valid_point?(%{lat: lat, lon: lon}),
    do: is_number(lat) && is_number(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
end
