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
    provider: "geoapify"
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
  @spec merge([t()], [t()], :activity | :accommodation) :: [t()]
  def merge(full, prefix, purpose \\ :activity) do
    (full ++ prefix)
    |> Enum.with_index()
    |> Enum.sort_by(fn {suggestion, index} ->
      # Preserve provider relevance between places with similarly small importance scores.
      {category_priority(suggestion, purpose), distant?(suggestion.distance),
       -Float.round((suggestion.importance || 0) / 1, 2), -confidence_rank(suggestion.confidence),
       index}
    end)
    |> Enum.uniq_by(fn {suggestion, _index} -> key(suggestion) end)
    |> Enum.uniq_by(fn {suggestion, _index} -> display_key(suggestion) end)
    |> Enum.take(5)
    |> Enum.map(&elem(&1, 0))
  end

  defp category_priority(suggestion, :accommodation) do
    if String.starts_with?(suggestion.category || "", "accommodation"), do: 0, else: 1
  end

  defp category_priority(_, _), do: 0

  defp distant?(distance), do: is_number(distance) && distance > 50_000
  defp confidence_rank(value) when is_number(value) and value > 0, do: 1
  defp confidence_rank(_), do: 0

  defp display_key(suggestion) do
    if valid_point?(suggestion) do
      {suggestion.provider, String.downcase(suggestion.name), suggestion.kind, suggestion.lat,
       suggestion.lon}
    else
      key(suggestion)
    end
  end

  @doc "Filters accommodation and transport locations from activity suggestions."
  @spec activity_place?(t()) :: boolean()
  def activity_place?(suggestion) do
    categories =
      (suggestion.category || "")
      |> String.downcase()
      |> String.split(";", trim: true)
      |> Enum.map(&String.trim/1)

    excluded = ~w(accommodation airport public_transport.train public_transport.subway
      public_transport.light_rail public_transport.monorail public_transport.platform)

    excluded_category? =
      Enum.any?(categories, fn category ->
        Enum.any?(excluded, &(category == &1 || String.starts_with?(category, &1 <> ".")))
      end)

    unclassified? = Enum.all?(categories, &(&1 in ["building", "building.transportation"]))

    !excluded_category? && !(unclassified? && accommodation_or_station_name?(suggestion.name))
  end

  @doc "Selects place categories appropriate to the form's search purpose."
  @spec allowed_for?(t(), :activity | :accommodation | :address) :: boolean()
  def allowed_for?(_suggestion, :address), do: true
  def allowed_for?(suggestion, :activity), do: activity_place?(suggestion)

  def allowed_for?(suggestion, :accommodation) do
    categories = String.split(suggestion.category || "", ";", trim: true)

    categories == [] ||
      Enum.any?(categories, fn category ->
        category = String.trim(category)

        category in ["building", "building.accommodation", "accommodation"] ||
          String.starts_with?(category, "accommodation.")
      end)
  end

  # Search responses sometimes omit categories. Use the supported display names as a fallback;
  # an explicitly categorized museum, restaurant, or shop keeps its category's meaning.
  defp accommodation_or_station_name?(name) do
    patterns = [
      ~r/\b(?:hotel|hostel|motel|airport|airfield|aerodrome)\b/iu,
      ~r/\bstation(?:\s*$|\s*;|\s+(?:exit|entrance|platform|terminal)\b)/iu,
      ~r/(?:^|\s)(?:аэропорт|аэродром|отель|гостиница|хостел|мотель|вокзал)(?:\s|$|[;,.])/iu,
      ~r/(?:^|\s)станция\s+метро(?:\s|$)/iu
    ]

    Enum.any?(patterns, &Regex.match?(&1, name))
  end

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

  defp valid_point?(%{lat: lat, lon: lon}),
    do: is_number(lat) && is_number(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
end
