defmodule HamsterTravel.Places.SearchPipeline do
  @moduledoc false

  alias HamsterTravel.Places.{PlaceSearch, PlaceSuggestion, SearchQueries, SearchRanking}

  @type result :: {:ok, [PlaceSuggestion.t()]} | {:error, PlaceSearch.error()}
  @type client :: %{
          request: (String.t(), String.t(), keyword() -> result()),
          acquire: (-> boolean())
        }

  @spec recover(result(), String.t(), keyword(), client()) :: result()
  def recover({:ok, results} = current, query, options, client) do
    if SearchRanking.strong?(results, options) do
      current
    else
      SearchQueries.fallbacks(query, options[:purpose], options)
      |> Enum.reduce_while(current, fn {text, fallback_options}, previous ->
        extra =
          if client.acquire.(),
            do: client.request.("search", text, fallback_options),
            else: {:error, :rate_limited}

        combined = merge_searches(extra, previous, options)

        if match?({:ok, [_ | _]}, combined) && SearchRanking.strong?(elem(combined, 1), options),
          do: {:halt, combined},
          else: {:cont, combined}
      end)
    end
  end

  def recover(result, _query, _options, _client), do: result

  @spec with_context(String.t(), keyword(), client()) :: result()
  def with_context(query, options, client) do
    primary = client.request.("search", query, options)
    qualified = SearchQueries.contextual(query, options)

    if qualified != query && client.acquire.() do
      options = prefer_response_language(options, primary)

      endpoint = if primary == {:ok, []}, do: "search", else: "autocomplete"

      combined =
        client.request.(endpoint, qualified, options) |> merge_searches(primary, options)

      if endpoint == "autocomplete",
        do: refine(combined, qualified, options, client),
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

  defp merge_searches({:ok, contextual}, {:ok, primary}, options),
    do: {:ok, PlaceSuggestion.merge(contextual, primary, options[:purpose], options)}

  defp merge_searches({:ok, _} = contextual, _, _), do: contextual
  defp merge_searches(_, primary, _), do: primary

  @spec refine(result(), String.t(), keyword(), client()) :: result()
  def refine({:ok, results} = current, query, options, client) do
    weak? = Enum.all?(results, &((&1.confidence || 0) <= 0))

    if weak? && client.acquire.() do
      extra = client.request.("search", query, prefer_response_language(options, current))
      merge_searches(extra, current, options)
    else
      current
    end
  end

  def refine(current, _, _, _), do: current
end
