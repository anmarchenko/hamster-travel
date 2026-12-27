defmodule HamsterTravel.Places.NearbySearch do
  @moduledoc false

  alias HamsterTravel.Places.{PlaceSuggestion, SearchDistance, SearchText}

  @categories %{
    "restaurants" => ~w(catering.restaurant catering.fast_food catering.food_court),
    "cafes" => ~w(catering.cafe),
    "groceries" => ~w(commercial.supermarket commercial.convenience),
    "sights" => ~w(tourism.attraction tourism.sights),
    "museums" => ~w(entertainment.museum),
    "parks" => ~w(leisure.park),
    "bars" => ~w(catering.bar catering.pub)
  }
  @limit 80

  @type bounds :: %{west: number(), south: number(), east: number(), north: number()}

  def limit, do: @limit

  def valid_query?(categories, bounds) do
    is_list(categories) && length(categories) in 1..map_size(@categories) &&
      Enum.all?(categories, &Map.has_key?(@categories, &1)) && valid_bounds?(bounds)
  end

  defp valid_bounds?(%{west: w, south: s, east: e, north: n}),
    do: valid_axis?(w, e, 180) && valid_axis?(s, n, 90)

  defp valid_bounds?(_), do: false

  defp valid_axis?(first, last, limit) when is_number(first) and is_number(last),
    do: first >= -limit && last <= limit && last > first && last - first <= 1

  defp valid_axis?(_, _, _), do: false

  def search(categories, bounds, options, request) do
    language = if options[:language] == "ru", do: "ru", else: "en"
    codes = categories |> Enum.flat_map(&Map.fetch!(@categories, &1)) |> Enum.uniq()

    params = [
      categories: Enum.join(codes, ","),
      filter: "rect:#{bounds.west},#{bounds.south},#{bounds.east},#{bounds.north}",
      bias: "proximity:#{(bounds.west + bounds.east) / 2},#{(bounds.south + bounds.north) / 2}",
      limit: @limit,
      lang: language,
      apiKey: Application.get_env(:hamster_travel, :places, [])[:api_key]
    ]

    case request.("v2/places", params, 5_000) do
      {:ok, %{status: 200, body: %{"features" => features}}} when is_list(features) ->
        {:ok,
         features
         |> Enum.take(@limit)
         |> Enum.map(&normalize(&1, language))
         |> Enum.reject(&is_nil/1)
         |> Enum.uniq_by(&PlaceSuggestion.key/1)
         |> deduplicate()}

      {:ok, %{status: 429}} ->
        {:error, :rate_limited}

      {:ok, %{status: status}} when status in [401, 403] ->
        {:error, :unavailable}

      _ ->
        {:error, :provider_error}
    end
  end

  def category(category, selected) when is_binary(category) do
    codes = String.split(category, ";")
    keys = if selected == [], do: Map.keys(@categories), else: selected

    Enum.find(keys, fn key ->
      prefixes = Map.get(@categories, key, [])

      Enum.any?(codes, fn code ->
        Enum.any?(prefixes, &(code == &1 || String.starts_with?(code, &1 <> ".")))
      end)
    end)
  end

  def category(_, _), do: nil

  defp deduplicate(places) do
    Enum.reduce(places, [], fn place, kept ->
      duplicate? =
        Enum.any?(kept, fn previous ->
          SearchText.normalize(place.name) == SearchText.normalize(previous.name) &&
            SearchDistance.with_distance(place, {previous.lat, previous.lon}).distance <= 25
        end)

      if duplicate?, do: kept, else: kept ++ [place]
    end)
  end

  defp normalize(%{"properties" => properties} = feature, language) when is_map(properties) do
    name = preferred_name(properties, language)
    point = coordinates(feature, properties)

    if valid_name?(name) && valid_id?(properties["place_id"]) &&
         PlaceSuggestion.valid_point?(point) do
      %PlaceSuggestion{
        name: name,
        address: properties["formatted"] || properties["address_line2"] || "",
        lat: point.lat,
        lon: point.lon,
        provider_id: properties["place_id"],
        language: language,
        category:
          properties
          |> Map.get("categories", [])
          |> List.wrap()
          |> Enum.filter(&is_binary/1)
          |> Enum.join(";"),
        kind: "amenity"
      }
    end
  end

  defp normalize(_, _), do: nil

  defp preferred_name(%{"name_international" => names} = properties, language) when is_map(names),
    do: names[language] || names["en"] || properties["name"]

  defp preferred_name(properties, _), do: properties["name"]

  defp valid_name?(name) when is_binary(name),
    do: byte_size(name) in 1..1024 && String.trim(name) != ""

  defp valid_name?(_), do: false
  defp valid_id?(id) when is_binary(id), do: byte_size(id) in 1..512
  defp valid_id?(_), do: false

  defp coordinates(
         %{"geometry" => %{"type" => "Point", "coordinates" => [lon, lat]}},
         properties
       ),
       do: %{lat: properties["lat"] || lat, lon: properties["lon"] || lon}

  defp coordinates(_, properties), do: %{lat: properties["lat"], lon: properties["lon"]}
end
