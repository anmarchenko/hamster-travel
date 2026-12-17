defmodule HamsterTravel.Places.GeoapifySearch do
  @moduledoc false
  @behaviour HamsterTravel.Places.PlaceSearch

  alias HamsterTravel.Places.{CategoryCache, PlaceDetails, PlaceSuggestion, RequestLimiter}

  @impl true
  def available?, do: is_binary(api_key()) && String.trim(api_key()) != ""

  @impl true
  def suggest_places(query, options),
    do: suggest("autocomplete", query, Keyword.put(options, :mode, :place))

  @impl true
  def search_places(query, options) do
    options = options |> Keyword.put(:mode, :place) |> Keyword.put_new(:purpose, :activity)
    primary = suggest("search", query, options)
    qualified = contextual_query(query, options)

    if qualified != query && RequestLimiter.allow?() do
      options = prefer_response_language(options, primary)
      endpoint = if primary == {:ok, []}, do: "search", else: "autocomplete"

      combined =
        suggest(endpoint, qualified, options) |> merge_searches(primary, options[:purpose])

      if endpoint == "autocomplete",
        do: refine_weak_search(combined, qualified, options),
        else: combined
    else
      primary
    end
  end

  defp prefer_response_language(options, {:ok, results}) do
    if Enum.any?(results, &(&1.language == "en")),
      do: Keyword.put(options, :language, "en"),
      else: options
  end

  defp prefer_response_language(options, _), do: options

  defp merge_searches({:ok, contextual}, {:ok, primary}, purpose),
    do: {:ok, PlaceSuggestion.merge(contextual, primary, purpose)}

  defp merge_searches({:ok, _} = contextual, _, _), do: contextual
  defp merge_searches(_, primary, _), do: primary

  defp refine_weak_search({:ok, results} = current, query, options) do
    weak? = Enum.all?(results, &((&1.confidence || 0) <= 0))

    if weak? && RequestLimiter.allow?() do
      extra = suggest("search", query, prefer_response_language(options, current))
      merge_searches(extra, current, options[:purpose])
    else
      current
    end
  end

  defp refine_weak_search(current, _, _), do: current

  @impl true
  def suggest_addresses(query, options),
    do: suggest("autocomplete", query, Keyword.put(options, :mode, :address))

  @impl true
  def place_details(id, options) do
    id |> request_details(language(options)) |> normalize_details(language(options))
  end

  defp request_details(id, language) do
    request_options = Application.get_env(:hamster_travel, :places_req_options, [])

    [
      url: "https://api.geoapify.com/v2/place-details",
      params: [id: id, features: "details", apiKey: api_key()] |> add_option(:lang, language),
      connect_options: [timeout: 2_000],
      receive_timeout: 3_000,
      retry: false
    ]
    |> Keyword.merge(request_options)
    |> Req.get()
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
      |> match_address(query, options)
      |> normalize_response(
        if(options[:mode] == :address, do: :address, else: options[:purpose] || :activity),
        response_language
      )
    else
      {:error, :unavailable}
    end
  end

  defp request(endpoint, params) do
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
  end

  defp english_fallback(
         {:ok, %{status: 200, body: %{"results" => results}}} = response,
         endpoint,
         params
       )
       when is_list(results) do
    needs_english? =
      params[:lang] != "en" && Enum.any?(results, &unreadable_result?(&1, params[:lang]))

    if needs_english? && RequestLimiter.allow?() do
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

  defp match_address(
         {:ok, %{status: 200, body: %{"results" => rows} = body} = response},
         query,
         options
       )
       when is_list(rows) do
    postcode = parsed_postcode(body)

    if options[:mode] == :address && postcode do
      house =
        case Regex.run(~r/^\s*(\d+(?:[-\/]\d+)*[A-Za-z]?)\s+\p{L}/u, query) do
          [_, value] -> value
          _ -> nil
        end

      rows = Enum.filter(rows, &address_matches?(&1, postcode, house))
      {:ok, %{response | body: Map.put(body, "results", rows)}}
    else
      {:ok, response}
    end
  end

  defp match_address(response, _, _), do: response

  defp parsed_postcode(%{"query" => %{"parsed" => %{"postcode" => value}}}) when is_binary(value),
    do: if(String.trim(value) != "", do: value)

  defp parsed_postcode(_), do: nil

  defp address_matches?(row, postcode, house) do
    compact(row["postcode"]) == compact(postcode) &&
      (is_nil(house) || house_number(row["housenumber"]) == house_number(house))
  end

  defp house_number(value) when is_binary(value), do: String.replace(value, ~r/\s/u, "")
  defp house_number(_), do: nil

  defp compact(value) when is_binary(value),
    do: value |> String.downcase() |> String.replace(~r/[\s-]/u, "")

  defp compact(_), do: nil

  defp contextual_query(query, options) do
    city = options[:city]

    if options[:mode] == :place && is_binary(city) &&
         String.trim(city) != "" &&
         !String.contains?(String.downcase(query), String.downcase(city)) do
      qualified = "#{query}, #{String.trim(city)}"
      if String.length(qualified) <= 256, do: qualified, else: query
    else
      query
    end
  end

  defp normalize_response(
         {:ok, %{status: 200, body: %{"results" => results}}},
         purpose,
         language
       )
       when is_list(results) do
    suggestions =
      results
      |> Enum.take(10)
      |> Enum.filter(&(purpose == :address || named?(&1)))
      |> Enum.map(&normalize(&1, language))
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(&PlaceSuggestion.allowed_for?(&1, purpose))
      |> classify_unknown_places(purpose)

    {:ok, suggestions}
  end

  defp normalize_response({:ok, %{status: 429}}, _, _), do: {:error, :rate_limited}

  defp normalize_response({:ok, %{status: status}}, _, _) when status in [401, 403],
    do: {:error, :unavailable}

  defp normalize_response(_, _, _), do: {:error, :provider_error}

  defp classify_unknown_places(suggestions, :address), do: suggestions

  defp classify_unknown_places(suggestions, purpose) do
    Enum.flat_map(suggestions, fn suggestion ->
      if suggestion.category in [nil, "", "building", "building.transportation"] &&
           is_binary(suggestion.provider_id) do
        case place_category(suggestion.provider_id) do
          {:ok, category} ->
            classified = %{suggestion | category: category}
            if PlaceSuggestion.allowed_for?(classified, purpose), do: [classified], else: []

          _ ->
            []
        end
      else
        [suggestion]
      end
    end)
  end

  defp place_category(id) do
    case CategoryCache.get(id) do
      {:ok, _} = cached -> cached
      :miss -> fetch_place_category(id)
    end
  end

  defp fetch_place_category(id) do
    if RequestLimiter.allow?() do
      case request_details(id, nil) do
        {:ok, %{status: 200, body: %{"features" => features}}} when is_list(features) ->
          properties =
            Enum.find_value(features, fn
              %{"properties" => %{"feature_type" => "details"} = properties} -> properties
              _ -> nil
            end)

          if properties do
            category = details_category(properties)
            CategoryCache.put(id, category)
            {:ok, category}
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

  defp details_category(%{"categories" => categories}) when is_list(categories),
    do: categories |> Enum.filter(&is_binary/1) |> Enum.join(";")

  defp details_category(properties), do: string(properties["category"])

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
