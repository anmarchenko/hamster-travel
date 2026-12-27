defmodule HamsterTravel.Places do
  @moduledoc "External place search and address autocomplete, independent of the GeoNames gazetteer."

  use Boundary,
    deps: [HamsterTravel.Utilities],
    exports: [
      CategoryCache,
      GeoapifyRequestLimiter,
      PlaceDetails,
      PlaceSuggestion
    ]

  alias HamsterTravel.Places.{
    GeoapifyRequestLimiter,
    GeoapifySearch,
    NearbySearch,
    PlaceSearch,
    PlaceSuggestion,
    Wikipedia
  }

  @spec available?() :: boolean()
  def available?, do: provider().available?()

  @doc "Finds named places in selected categories inside a neighbourhood-sized map viewport."
  @spec nearby_places([String.t()], map(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def nearby_places(categories, bounds, options \\ []) do
    cond do
      !NearbySearch.valid_query?(categories, bounds) ->
        {:error, :invalid_query}

      !available?() || !function_exported?(provider(), :nearby_places, 3) ->
        {:error, :unavailable}

      !GeoapifyRequestLimiter.acquire() ->
        {:error, :rate_limited}

      true ->
        provider().nearby_places(
          Enum.uniq(categories),
          bounds,
          Keyword.take(options, [:language])
        )
    end
  end

  @doc "Returns the discovery group for a provider category."
  @spec nearby_category(String.t() | nil, [String.t()]) :: String.t() | nil
  def nearby_category(category, selected \\ []), do: NearbySearch.category(category, selected)

  @spec nearby_limit() :: pos_integer()
  def nearby_limit, do: NearbySearch.limit()

  @spec suggest_places(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def suggest_places(query, options \\ []), do: suggest(:suggest_places, query, options)

  @spec search_places(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def search_places(query, options \\ []), do: suggest(:search_places, query, options)

  @spec suggest_addresses(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def suggest_addresses(query, options \\ []), do: suggest(:suggest_addresses, query, options)

  @doc "Completes all lookup phases before returning the final ranked suggestions."
  @spec lookup(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def lookup(query, options \\ []) do
    mode = Keyword.get(options, :mode, :place)
    purpose = Keyword.get(options, :purpose, :activity)

    results =
      lookup_operations(mode, purpose)
      |> Task.async_stream(&apply(__MODULE__, &1, [query, options]),
        max_concurrency: 2,
        timeout: 45_000,
        on_timeout: :kill_task
      )
      |> Enum.map(fn
        {:ok, result} -> result
        {:exit, _} -> {:error, :provider_error}
      end)

    suggestions =
      Enum.flat_map(results, fn
        {:ok, places} -> places
        _ -> []
      end)

    options =
      if Enum.any?(suggestions, &(&1.language == "en")),
        do: Keyword.put(options, :language, "en"),
        else: options

    suggestions =
      if mode == :place,
        do: PlaceSuggestion.merge(suggestions, [], purpose, Keyword.put(options, :query, query)),
        else: suggestions

    suggestions =
      if Keyword.get(options, :name_only, false),
        do: Enum.uniq_by(suggestions, &String.downcase(String.trim(&1.name))),
        else: suggestions

    case {suggestions, Enum.find(results, &match?({:error, _}, &1))} do
      {[], {:error, _} = error} -> error
      _ -> {:ok, suggestions}
    end
  end

  defp lookup_operations(:address, _purpose), do: [:suggest_addresses]

  defp lookup_operations(:place, purpose) when purpose in [:activity, :accommodation],
    do: [:search_places, :suggest_places]

  defp lookup_operations(:place, _purpose), do: [:search_places]

  @doc "Loads optional details for a server-confirmed suggestion."
  @spec place_details(PlaceSuggestion.t(), keyword()) ::
          {:ok, HamsterTravel.Places.PlaceDetails.t()} | {:error, PlaceSearch.error()}
  def place_details(suggestion, options \\ [])

  def place_details(%PlaceSuggestion{provider: "geoapify", provider_id: id}, options)
      when is_binary(id) and byte_size(id) in 1..512 do
    cond do
      !available?() -> {:error, :unavailable}
      !GeoapifyRequestLimiter.acquire() -> {:error, :rate_limited}
      true -> load_details(id, options)
    end
  end

  def place_details(_, _), do: {:error, :invalid_query}

  @doc "Resolves the address and optional matched details of a clicked map place."
  @spec map_place_details(map(), keyword()) ::
          {:ok, HamsterTravel.Places.PlaceDetails.t()} | {:error, PlaceSearch.error()}
  def map_place_details(place, options \\ []) do
    cond do
      !match?(%{name: name, lat: _, lon: _} when is_binary(name), place) ->
        {:error, :invalid_query}

      !PlaceSuggestion.valid_point?(place) ->
        {:error, :invalid_query}

      String.trim(place.name) == "" || byte_size(place.name) > 1024 ->
        {:error, :invalid_query}

      !available?() ->
        {:error, :unavailable}

      !function_exported?(provider(), :map_place_details, 2) ->
        {:error, :unavailable}

      !GeoapifyRequestLimiter.acquire() ->
        {:error, :rate_limited}

      true ->
        with {:ok, details} <-
               provider().map_place_details(place, Keyword.take(options, [:language])) do
          {:ok, Wikipedia.enrich(details, options[:language])}
        end
    end
  end

  defp load_details(id, options) do
    with {:ok, details} <- provider().place_details(id, Keyword.take(options, [:language])) do
      details =
        if Keyword.get(options, :introduction, true),
          do: Wikipedia.enrich(details, options[:language]),
          else: details

      {:ok, details}
    end
  end

  defp suggest(operation, query, options) when is_binary(query) do
    query = String.trim(query)

    cond do
      String.length(query) < 3 ->
        {:ok, []}

      String.length(query) > 256 ->
        {:error, :invalid_query}

      !available?() ->
        {:error, :unavailable}

      !GeoapifyRequestLimiter.acquire() ->
        {:error, :rate_limited}

      true ->
        search(
          operation,
          query,
          Keyword.take(options, [:language, :bias, :country_codes, :city, :purpose])
        )
    end
  end

  defp suggest(_operation, _query, _options), do: {:error, :invalid_query}

  defp search(operation, query, options) do
    case apply(provider(), operation, [query, options]) do
      {:ok, suggestions} when operation != :suggest_addresses ->
        {:ok,
         suggestions
         |> PlaceSuggestion.merge(
           [],
           options[:purpose] || :activity,
           Keyword.put(options, :query, query)
         )}

      {:ok, suggestions} ->
        {:ok, Enum.take(suggestions, 5)}

      result ->
        result
    end
  end

  defp provider,
    do: Application.get_env(:hamster_travel, :places, [])[:provider] || GeoapifySearch
end
