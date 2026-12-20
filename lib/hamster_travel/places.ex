defmodule HamsterTravel.Places do
  @moduledoc "External place search and address autocomplete, independent of the GeoNames gazetteer."

  use Boundary,
    deps: [HamsterTravel.Utilities],
    exports: [CategoryCache, GeoapifyRequestLimiter, PlaceDetails, PlaceSuggestion]

  alias HamsterTravel.Places.{
    GeoapifyRequestLimiter,
    GeoapifySearch,
    PlaceSearch,
    PlaceSuggestion,
    Wikipedia
  }

  @spec available?() :: boolean()
  def available?, do: provider().available?()

  @spec suggest_places(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def suggest_places(query, options \\ []), do: suggest(:suggest_places, query, options)

  @spec search_places(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def search_places(query, options \\ []), do: suggest(:search_places, query, options)

  @spec suggest_addresses(String.t(), keyword()) ::
          {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  def suggest_addresses(query, options \\ []), do: suggest(:suggest_addresses, query, options)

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
