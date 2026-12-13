defmodule HamsterTravel.Places.GeoapifySearch do
  @moduledoc false
  @behaviour HamsterTravel.Places.PlaceSearch

  alias HamsterTravel.Places.{PlaceDetails, PlaceSuggestion}

  @impl true
  def available?, do: is_binary(api_key()) && String.trim(api_key()) != ""

  @impl true
  def suggest_places(query, options),
    do: suggest("autocomplete", query, Keyword.put(options, :type, "amenity"))

  @impl true
  def search_places(query, options),
    do: suggest("search", query, Keyword.put(options, :type, "amenity"))

  @impl true
  def suggest_addresses(query, options), do: suggest("autocomplete", query, options)

  @impl true
  def place_details(id, options) do
    request_options = Application.get_env(:hamster_travel, :places_req_options, [])

    [
      url: "https://api.geoapify.com/v2/place-details",
      params: [id: id, features: "details", lang: language(options), apiKey: api_key()],
      connect_options: [timeout: 2_000],
      receive_timeout: 3_000,
      retry: false
    ]
    |> Keyword.merge(request_options)
    |> Req.get()
    |> normalize_details(language(options))
  end

  defp normalize_details({:ok, %{status: 200, body: %{"features" => features}}}, language)
       when is_list(features) do
    properties =
      Enum.find_value(features, fn
        %{"properties" => %{"feature_type" => "details"} = properties} -> properties
        _ -> nil
      end) || %{}

    wiki = if is_map(properties["wiki_and_media"]), do: properties["wiki_and_media"], else: %{}

    {:ok,
     %PlaceDetails{
       name: preferred_name(properties, language),
       website: PlaceDetails.website_url(properties["website"]),
       opening_hours: string(properties["opening_hours"]),
       wikipedia: string(wiki["wikipedia"]),
       wikidata: string(wiki["wikidata"])
     }}
  end

  defp normalize_details({:ok, %{status: 429}}, _), do: {:error, :rate_limited}

  defp normalize_details({:ok, %{status: status}}, _) when status in [401, 403],
    do: {:error, :unavailable}

  defp normalize_details(_, _), do: {:error, :provider_error}

  defp preferred_name(properties, language) do
    names =
      if is_map(properties["name_international"]), do: properties["name_international"], else: %{}

    [names[language], names["en"], properties["name"]]
    |> Enum.find_value(fn
      value when is_binary(value) -> if String.trim(value) != "", do: String.trim(value)
      _ -> nil
    end)
  end

  defp suggest(endpoint, query, options) do
    if available?() do
      params =
        [
          text: query,
          apiKey: api_key(),
          format: "json",
          limit: if(options[:type], do: 10, else: 5),
          lang: language(options)
        ]
        |> add_option(:type, options[:type])
        |> add_bias(options[:bias])
        |> add_countries(options[:country_codes])

      request_options = Application.get_env(:hamster_travel, :places_req_options, [])

      [
        url: "https://api.geoapify.com/v1/geocode/#{endpoint}",
        params: params,
        connect_options: [timeout: 2_000],
        receive_timeout: if(endpoint == "search", do: 5_000, else: 3_000),
        retry: false
      ]
      |> Keyword.merge(request_options)
      |> Req.get()
      |> normalize_response(options[:type] == "amenity")
    else
      {:error, :unavailable}
    end
  end

  defp normalize_response({:ok, %{status: 200, body: %{"results" => results}}}, named_places?)
       when is_list(results) do
    suggestions =
      results
      |> Enum.take(10)
      |> Enum.filter(&(!named_places? || named?(&1)))
      |> Enum.map(&normalize/1)
      |> Enum.reject(&is_nil/1)

    {:ok, suggestions}
  end

  defp normalize_response({:ok, %{status: 429}}, _), do: {:error, :rate_limited}

  defp normalize_response({:ok, %{status: status}}, _) when status in [401, 403],
    do: {:error, :unavailable}

  defp normalize_response(_, _), do: {:error, :provider_error}

  defp named?(%{"name" => name}) when is_binary(name), do: String.trim(name) != ""
  defp named?(_), do: false

  defp normalize(%{"formatted" => address} = result) when is_binary(address) and address != "" do
    name = result["name"] || result["address_line1"] || address

    if is_binary(name) do
      %PlaceSuggestion{
        name: name,
        address: address,
        address_details: string(result["address_line2"]),
        category: string(result["category"]),
        importance: importance(result),
        distance: number(result["distance"]),
        lat: number(result["lat"]),
        lon: number(result["lon"]),
        provider_id: string(result["place_id"]),
        kind: string(result["result_type"])
      }
    end
  end

  defp normalize(_), do: nil
  defp importance(%{"rank" => %{"importance" => value}}), do: number(value)
  defp importance(_), do: nil
  defp number(value) when is_number(value), do: value / 1
  defp number(_), do: nil
  defp string(value) when is_binary(value), do: value
  defp string(_), do: nil
  defp language(options), do: if(options[:language] == "ru", do: "ru", else: "en")
  defp add_option(params, _key, nil), do: params
  defp add_option(params, key, value), do: Keyword.put(params, key, value)

  defp add_bias(params, {lat, lon})
       when is_number(lat) and is_number(lon) and lat >= -90 and lat <= 90 and lon >= -180 and
              lon <= 180,
       do: Keyword.put(params, :bias, "proximity:#{lon},#{lat}")

  defp add_bias(params, _), do: Keyword.put(params, :bias, "countrycode:none")

  defp add_countries(params, codes) when is_list(codes) do
    countries =
      codes
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.downcase/1)
      |> Enum.filter(&Regex.match?(~r/^[a-z]{2}$/, &1))
      |> Enum.uniq()

    if countries == [],
      do: params,
      else: Keyword.put(params, :filter, "countrycode:#{Enum.join(countries, ",")}")
  end

  defp add_countries(params, _), do: params
  defp api_key, do: Application.get_env(:hamster_travel, :places, [])[:api_key]
end
