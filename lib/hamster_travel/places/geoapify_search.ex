defmodule HamsterTravel.Places.GeoapifySearch do
  @moduledoc false
  @behaviour HamsterTravel.Places.PlaceSearch

  alias HamsterTravel.Places.{
    AddressSearch,
    CategoryCache,
    GeoapifyRequestLimiter,
    NearbySearch,
    PlaceDetails,
    PlaceSuggestion,
    SearchPolicy,
    SearchRanking,
    SearchText,
    StationSearch
  }

  @impl true
  def available?, do: is_binary(api_key()) && String.trim(api_key()) != ""

  @impl true
  def suggest_places(query, options) do
    policy = SearchPolicy.for_purpose(options[:purpose] || :activity)
    {query, options} = policy.prepare_query(query, Keyword.put(options, :query, query))
    suggest("autocomplete", query, Keyword.put(options, :mode, :place))
  end

  @impl true
  def search_places(query, options) do
    options =
      options
      |> Keyword.put(:query, query)
      |> Keyword.put(:mode, :place)
      |> Keyword.put_new(:purpose, :activity)

    policy = SearchPolicy.for_purpose(options[:purpose])
    {query, options} = policy.prepare_query(query, options)

    policy.search(query, options, %{
      request: &suggest/3,
      acquire: &GeoapifyRequestLimiter.acquire/0
    })
  end

  @impl true
  def suggest_addresses(query, options),
    do:
      AddressSearch.search(query, options, %{
        request: &suggest/3,
        acquire: &GeoapifyRequestLimiter.acquire/0
      })

  @impl true
  def place_details(id, options) do
    id |> request_details(language(options)) |> normalize_details(language(options))
  end

  @impl true
  def nearby_places(categories, bounds, options),
    do: NearbySearch.search(categories, bounds, options, &get/3)

  @impl true
  def map_place_details(place, options) do
    language = language(options)

    params = [
      lat: place.lat,
      lon: place.lon,
      features: "details",
      apiKey: api_key(),
      lang: language
    ]

    result = get("v2/place-details", params, 3_000) |> normalize_details(language)

    details =
      case result do
        {:ok, details} -> matched_map_details(details, place.name)
        _ -> %PlaceDetails{}
      end

    if details.address do
      {:ok, details}
    else
      fallback = if match?({:ok, _}, result), do: {:ok, details}, else: result
      reverse_map_address(place, language, details, fallback)
    end
  end

  defp reverse_map_address(place, language, details, original) do
    if GeoapifyRequestLimiter.acquire() do
      params = [
        lat: place.lat,
        lon: place.lon,
        lang: language,
        format: "json",
        limit: 1,
        apiKey: api_key()
      ]

      case get("v1/geocode/reverse", params, 3_000) do
        {:ok, %{status: 200, body: %{"results" => [result | _]}}} ->
          {:ok, %{details | address: string(result["formatted"])}}

        _ ->
          original
      end
    else
      original
    end
  end

  defp matched_map_details(details, name) do
    expected = SearchText.normalize(name)
    terms = MapSet.new(SearchText.terms(name, nil))

    matched? =
      Enum.any?([details.name | details.aliases], fn candidate ->
        is_binary(candidate) &&
          (SearchText.normalize(candidate) == expected ||
             (MapSet.size(terms) > 0 && MapSet.new(SearchText.terms(candidate, nil)) == terms))
      end)

    if matched?, do: details, else: %PlaceDetails{}
  end

  defp request_details(id, language) do
    params = [id: id, features: "details", apiKey: api_key()] |> add_option(:lang, language)
    get("v2/place-details", params, 3_000)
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
       address: string(properties["formatted"]) || string(properties["address_line2"]),
       provider_id: string(properties["place_id"]),
       aliases: aliases(properties),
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
          limit: if(options[:mode] == :place, do: 10, else: 5),
          lang: language(options)
        ]
        |> add_option(
          :type,
          if(endpoint == "autocomplete" && options[:mode] == :place, do: "amenity")
        )
        |> add_bias(options[:bias])
        |> add_countries(options[:country_codes])

      {response, response_language} =
        endpoint |> request(params) |> english_fallback(endpoint, params)

      response
      |> AddressSearch.match_response(query, options)
      |> normalize_response(
        if(options[:mode] == :address, do: :address, else: options[:purpose] || :activity),
        response_language,
        options[:airport_code],
        options
      )
    else
      {:error, :unavailable}
    end
  end

  defp request(endpoint, params) do
    timeout = if endpoint == "search", do: 5_000, else: 3_000
    get("v1/geocode/#{endpoint}", params, timeout)
  end

  defp get(path, params, timeout) do
    request_options = Application.get_env(:hamster_travel, :places_req_options, [])

    [
      url: "https://api.geoapify.com/#{path}",
      params: params,
      connect_options: [timeout: 2_000],
      receive_timeout: timeout,
      retry: false
    ]
    |> Keyword.merge(request_options)
    |> Req.get()
  end

  defp english_fallback(
         {:ok, %{status: 200, body: %{"results" => results}}} = response,
         endpoint,
         params
       )
       when is_list(results) do
    needs_english? =
      params[:lang] != "en" && Enum.any?(results, &unreadable_result?(&1, params[:lang]))

    if needs_english? && GeoapifyRequestLimiter.acquire() do
      case request(endpoint, Keyword.put(params, :lang, "en")) do
        {:ok, %{status: 200, body: %{"results" => [_ | _]}}} = english -> {english, "en"}
        _ -> {response, params[:lang]}
      end
    else
      {response, params[:lang]}
    end
  end

  defp english_fallback(response, _, params), do: {response, params[:lang]}

  defp unreadable_result?(result, language) when is_map(result) do
    Enum.any?(
      [result["name"], result["formatted"]],
      &PlaceSuggestion.needs_name_fallback?(&1, language)
    )
  end

  defp unreadable_result?(_, _), do: false

  defp normalize_response(
         {:ok, %{status: 200, body: %{"results" => results}}},
         purpose,
         language,
         airport_code,
         options
       )
       when is_list(results) do
    suggestions =
      results
      |> Enum.take(10)
      |> Enum.filter(&(purpose == :address || named?(&1)))
      |> Enum.map(&normalize(&1, language))
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(&preliminary_match?(&1, purpose))
      |> classify_places(purpose, airport_code, options)
      |> Enum.filter(&PlaceSuggestion.allowed_for?(&1, purpose))

    {:ok, suggestions}
  end

  defp normalize_response({:ok, %{status: 429}}, _, _, _, _), do: {:error, :rate_limited}

  defp normalize_response({:ok, %{status: status}}, _, _, _, _) when status in [401, 403],
    do: {:error, :unavailable}

  defp normalize_response(_, _, _, _, _), do: {:error, :provider_error}

  defp preliminary_match?(suggestion, purpose) do
    unclassified? = suggestion.category in [nil, "", "building", "building.transportation"]
    station? = purpose in [:airport, :train_station, :bus_station, :ferry_terminal]
    (station? && unclassified?) || PlaceSuggestion.allowed_for?(suggestion, purpose)
  end

  defp classify_places(suggestions, :airport, code, _options) when is_binary(code),
    do: StationSearch.classify_airports(suggestions, code, &classify_place/1)

  defp classify_places(suggestions, :address, _code, _options), do: suggestions

  defp classify_places(suggestions, purpose, _code, options) do
    alias_ids =
      suggestions
      |> Enum.filter(&needs_aliases?(&1, purpose, options))
      |> Enum.take(2)
      |> Enum.map(& &1.provider_id)

    suggestions
    |> Task.async_stream(&classify_suggestion(&1, purpose, &1.provider_id in alias_ids),
      max_concurrency: 3,
      ordered: true,
      timeout: :infinity
    )
    |> Enum.flat_map(fn {:ok, results} -> results end)
  end

  defp needs_aliases?(suggestion, purpose, options) do
    threshold = SearchPolicy.for_purpose(purpose).alias_threshold()
    (suggestion.confidence || 0) > 0 && SearchRanking.score(suggestion, options) < threshold
  end

  defp classify_suggestion(suggestion, purpose, aliases?) do
    if classification_needed?(suggestion, purpose, aliases?) do
      case classify_place(suggestion, aliases?) do
        {:ok, classified} ->
          if PlaceSuggestion.allowed_for?(classified, purpose), do: [classified], else: []

        _ ->
          if aliases? && PlaceSuggestion.allowed_for?(suggestion, purpose),
            do: [suggestion],
            else: []
      end
    else
      [suggestion]
    end
  end

  defp classification_needed?(suggestion, purpose, aliases?),
    do:
      is_binary(suggestion.provider_id) &&
        (aliases? || purpose == :airport ||
           suggestion.category in [nil, "", "building", "building.transportation"])

  defp classify_place(suggestion, aliases? \\ false)

  defp classify_place(%{provider_id: id} = suggestion, aliases?) when is_binary(id) do
    with {:ok, classification} <- place_classification(id, aliases?) do
      {:ok,
       %{
         suggestion
         | category: classification.category,
           airport_codes: classification.airport_codes,
           aliases: Enum.uniq(suggestion.aliases ++ Map.get(classification, :aliases, []))
       }}
    end
  end

  defp classify_place(_suggestion, _aliases?), do: {:error, :provider_error}

  defp place_classification(id, aliases?) do
    case CategoryCache.get(id) do
      {:ok, classification} when aliases? ->
        if Map.has_key?(classification, :aliases),
          do: {:ok, classification},
          else: fetch_place_classification(id)

      {:ok, _} = cached ->
        cached

      :miss ->
        fetch_place_classification(id)
    end
  end

  defp fetch_place_classification(id) do
    if GeoapifyRequestLimiter.acquire() do
      case request_details(id, nil) do
        {:ok, %{status: 200, body: %{"features" => features}}} when is_list(features) ->
          properties =
            Enum.find_value(features, fn
              %{"properties" => %{"feature_type" => "details"} = properties} -> properties
              _ -> nil
            end)

          if properties do
            classification = %{
              category: details_category(properties),
              airport_codes: airport_codes(properties),
              aliases: aliases(properties)
            }

            CategoryCache.put(id, classification)
            {:ok, classification}
          else
            {:error, :provider_error}
          end

        _ ->
          {:error, :provider_error}
      end
    else
      {:error, :rate_limited}
    end
  end

  defp airport_codes(properties) do
    airport = if is_map(properties["airport"]), do: properties["airport"], else: %{}
    raw = get_in(properties, ["datasource", "raw"])
    raw = if is_map(raw), do: raw, else: %{}

    [airport["iata"], airport["icao"], raw["iata"], raw["icao"]]
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.upcase(String.trim(&1)))
    |> Enum.filter(&Regex.match?(~r/^[A-Z]{3,4}$/, &1))
    |> Enum.uniq()
  end

  defp aliases(properties) do
    raw = get_in(properties, ["datasource", "raw"])
    raw = if is_map(raw), do: raw, else: %{}
    international = properties["name_international"]
    international = if is_map(international), do: international, else: %{}

    names =
      Enum.flat_map(raw, fn {key, value} ->
        if key in ["name", "alt_name", "old_name", "official_name", "short_name"] ||
             String.starts_with?(key, "name:"), do: [value], else: []
      end)

    brand = raw["brand"] || raw["operator"]

    branded =
      if is_binary(brand),
        do: ["#{brand} #{properties["name"]}", "#{brand} #{raw["name"]}"],
        else: []

    [properties["name"] | names ++ Map.values(international) ++ branded]
    |> Enum.filter(&is_binary/1)
    |> Enum.flat_map(&String.split(&1, ";", trim: true))
    |> Enum.uniq()
  end

  defp details_category(properties) do
    categories =
      case properties["categories"] do
        values when is_list(values) -> Enum.filter(values, &is_binary/1)
        _ -> List.wrap(string(properties["category"]))
      end

    raw_category = transport_category(get_in(properties, ["datasource", "raw"]))
    (categories ++ List.wrap(raw_category)) |> Enum.uniq() |> Enum.join(";")
  end

  # Some transport features only have accessibility categories in Geoapify's details.
  defp transport_category(%{"amenity" => "bus_station"}), do: "public_transport.bus"
  defp transport_category(%{"amenity" => "ferry_terminal"}), do: "public_transport.ferry"

  defp transport_category(%{"railway" => railway}) when railway in ["station", "halt"],
    do: "public_transport.train"

  defp transport_category(%{"harbour" => "yes"}), do: "maritime"
  defp transport_category(%{"leisure" => "marina"}), do: "maritime.marina"
  defp transport_category(_), do: nil

  defp named?(%{"result_type" => kind})
       when kind in ["country", "state", "county", "city", "suburb", "district", "postcode"],
       do: false

  defp named?(%{"name" => name}) when is_binary(name), do: String.trim(name) != ""

  defp named?(%{"result_type" => "street", "address_line1" => name}) when is_binary(name),
    do: String.trim(name) != ""

  defp named?(_), do: false

  defp normalize(%{"formatted" => address} = result, language)
       when is_binary(address) and address != "" do
    name = result["name"] || result["address_line1"] || address

    if is_binary(name) do
      %PlaceSuggestion{
        name: name,
        aliases: aliases(result),
        address: address,
        address_details: string(result["address_line2"]),
        category: string(result["category"]),
        importance: importance(result),
        confidence: confidence(result),
        language: language,
        distance: number(result["distance"]),
        lat: number(result["lat"]),
        lon: number(result["lon"]),
        provider_id: string(result["place_id"]),
        kind: string(result["result_type"])
      }
    end
  end

  defp normalize(_, _), do: nil
  defp importance(%{"rank" => %{"importance" => value}}), do: number(value)
  defp importance(_), do: nil
  defp confidence(%{"rank" => %{"confidence" => value}}), do: number(value)
  defp confidence(_), do: nil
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
