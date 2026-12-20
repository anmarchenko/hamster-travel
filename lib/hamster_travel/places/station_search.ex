defmodule HamsterTravel.Places.StationSearch do
  @moduledoc "Transfer search: airports, rail and bus stations, ferry terminals and free-form stops."
  @behaviour HamsterTravel.Places.SearchPolicy

  alias HamsterTravel.Places.{
    PlaceSuggestion,
    SearchCategories,
    SearchPipeline,
    SearchQueries,
    SearchRanking
  }

  @impl true
  def search(query, options, client) do
    qualified = SearchQueries.contextual(query, options)
    primary = client.request.("autocomplete", qualified, options)

    result =
      if exact_code_result?(primary, options[:airport_code]),
        do: primary,
        else: SearchPipeline.refine(primary, qualified, options, client)

    if options[:purpose] == :airport,
      do: result,
      else: SearchPipeline.recover(result, query, options, client)
  end

  defp exact_code_result?({:ok, results}, code), do: Enum.any?(results, &code_match?(&1, code))
  defp exact_code_result?(_, _), do: false

  @impl true
  def prepare_query(query, options) do
    if options[:purpose] == :airport && Regex.match?(~r/^[a-z]{3,4}$/i, String.trim(query)) do
      {String.upcase(String.trim(query)) <> " airport",
       options
       |> Keyword.put(:airport_code, String.upcase(String.trim(query)))
       |> Keyword.put(:country_codes, [])
       |> Keyword.put(:bias, nil)
       |> Keyword.put(:city, nil)}
    else
      {query, options}
    end
  end

  @impl true
  def simplify_query(query, city), do: SearchQueries.simplify(query, city)

  @impl true
  def legacy_priority(_place), do: {0, 0}

  @impl true
  def alias_threshold, do: 0.5

  @impl true
  def city_in_query?(query, city),
    do: String.ends_with?(String.downcase(query), ", #{String.downcase(String.trim(city))}")

  @impl true
  def allowed?(suggestion, :airport) do
    facilities =
      ~w(airport airport.airfield airport.gliding airport.international airport.military airport.private)

    airport_categories =
      SearchCategories.list(suggestion.category)
      |> Enum.filter(&(&1 == "airport" || String.starts_with?(&1, "airport.")))

    airport_categories != [] && Enum.all?(airport_categories, &(&1 in facilities))
  end

  def allowed?(suggestion, purpose)
      when purpose in [:train_station, :bus_station, :ferry_terminal] do
    prefixes =
      case purpose do
        :train_station -> ["public_transport.train"]
        :bus_station -> ["public_transport.bus"]
        :ferry_terminal -> ["public_transport.ferry", "man_made.pier", "maritime"]
      end

    categories =
      SearchCategories.list(suggestion.category)
      |> Enum.reject(&(&1 == ""))

    # GeoNames venues can remain uncategorized after a successful details lookup.
    categories == [] ||
      Enum.any?(categories, &SearchCategories.matches?(&1, prefixes))
  end

  def allowed?(_suggestion, :transfer), do: true

  @impl true
  def relevant?(candidate, query, options) do
    if options[:purpose] == :airport do
      code = String.upcase(String.trim(options[:query]))

      allowed?(candidate.place, :airport) &&
        (!Regex.match?(~r/^[A-Z]{3,4}$/, code) || code in candidate.place.airport_codes)
    else
      query == [] ||
        (candidate.place.kind != "street" && station_match?(candidate.place, candidate.score))
    end
  end

  defp station_match?(%{category: category}, score) when category in [nil, ""], do: score >= 0.8

  defp station_match?(place, score),
    do: score >= 0.4 || (is_number(place.distance) && place.distance <= 25_000)

  @impl true
  def intent_match?(_place, _options), do: true

  @impl true
  def shortlist(candidates, query, options) do
    if options[:purpose] == :airport do
      candidates
    else
      candidates
      |> SearchRanking.prefer_local()
      |> SearchRanking.within_best(query, if(length(query) == 1, do: 0.2, else: 0.13))
    end
  end

  @impl true
  def category_rank(place), do: if(place.category in [nil, ""], do: 1, else: 0)

  @spec code_match?(PlaceSuggestion.t(), String.t() | nil) :: boolean()
  def code_match?(_suggestion, nil), do: false

  def code_match?(suggestion, code),
    do: code in suggestion.airport_codes && allowed?(suggestion, :airport)

  @spec classify_airports([PlaceSuggestion.t()], String.t(), (PlaceSuggestion.t() ->
                                                                {:ok, PlaceSuggestion.t()}
                                                                | {:error, atom()})) :: [
          PlaceSuggestion.t()
        ]
  def classify_airports(suggestions, code, classify) do
    Enum.reduce_while(suggestions, [], fn suggestion, fallback ->
      case classify.(suggestion) do
        {:ok, classified} ->
          cond do
            code_match?(classified, code) ->
              {:halt, [classified]}

            allowed?(classified, :airport) ->
              {:cont, [classified | fallback]}

            true ->
              {:cont, fallback}
          end

        _ ->
          {:cont, fallback}
      end
    end)
    |> Enum.reverse()
  end
end
