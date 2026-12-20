defmodule HamsterTravel.Places.HotelSearch do
  @moduledoc "Hotel search: property identity, booking-name recovery and branch relevance."
  @behaviour HamsterTravel.Places.SearchPolicy

  alias HamsterTravel.Places.{
    SearchCategories,
    SearchDistance,
    SearchPipeline,
    SearchQueries,
    SearchRanking,
    SearchText
  }

  @lodging ~r/\b(?:hotel|hostel|motel|ryokan|luxury|apartments?|collection|select|premium|the)\b/iu

  @impl true
  def search(query, options, client) do
    SearchPipeline.with_context(query, options, client)
    |> SearchPipeline.recover(query, options, client)
  end

  @impl true
  def prepare_query(query, options), do: {query, options}

  @impl true
  def city_in_query?(query, city), do: SearchQueries.city_in_query?(query, city)

  @impl true
  def alias_threshold, do: 0.8

  @impl true
  def simplify_query(query, city) do
    query = SearchQueries.without_parentheses(query)
    branded? = Regex.match?(~r/,\s*(?:a|an)\s+.*hotel\b/iu, query)
    query = if branded?, do: hd(String.split(query, ",")) <> " hotel", else: query
    result = SearchQueries.simplify(query, city, @lodging)
    if branded?, do: result <> " hotel", else: result
  end

  @impl true
  def allowed?(suggestion, _purpose) do
    categories = SearchCategories.list(suggestion.category)

    suggestion.kind != "street" &&
      (categories == [] ||
         Enum.any?(categories, fn category ->
           category in ["building", "building.accommodation", "accommodation"] ||
             String.starts_with?(category, "accommodation.")
         end))
  end

  @impl true
  def relevant?(_candidate, [], _options), do: true

  def relevant?(%{place: place, score: score}, query, options) do
    specific? = length(SearchText.terms(options[:query], nil)) > 1
    remote_partial? = specific? && SearchDistance.distant?(place.distance) && score < 1.0
    score >= if(length(query) > 1, do: 0.65, else: 0.45) && !remote_partial?
  end

  @impl true
  def intent_match?(_place, _options), do: true

  @impl true
  def shortlist(candidates, query, _options) do
    candidates
    |> SearchRanking.prefer_local()
    |> SearchRanking.within_best(query, if(length(query) == 1, do: 0.2, else: 0.04))
  end

  @impl true
  def category_rank(place),
    do: if(String.starts_with?(place.category || "", "accommodation"), do: 0, else: 1)

  @impl true
  def legacy_priority(place) do
    name_priority =
      if is_number(place.confidence) && place.confidence > 0, do: -place.confidence, else: 0

    {name_priority, category_rank(place)}
  end
end
