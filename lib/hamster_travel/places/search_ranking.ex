defmodule HamsterTravel.Places.SearchRanking do
  @moduledoc false

  alias HamsterTravel.Places.{
    PlaceSuggestion,
    SearchCategories,
    SearchDistance,
    SearchPolicy,
    SearchText
  }

  @type candidate :: %{place: PlaceSuggestion.t(), score: float(), index: non_neg_integer()}

  @spec rank([PlaceSuggestion.t()], atom(), keyword()) :: [PlaceSuggestion.t()]
  def rank(suggestions, purpose, options) do
    policy = SearchPolicy.for_purpose(purpose)
    options = Keyword.put(options, :purpose, purpose)
    query = SearchText.terms(options[:query], options[:city])

    suggestions
    |> Enum.filter(&policy.allowed?(&1, purpose))
    |> Enum.with_index()
    |> Enum.map(fn {place, index} ->
      place = SearchDistance.with_distance(place, options[:bias])
      %{place: place, score: SearchText.score(place, options), index: index}
    end)
    |> Enum.filter(&policy.relevant?(&1, query, options))
    |> policy.shortlist(query, options)
    |> Enum.sort_by(&rank_key(&1, policy, options))
    |> Enum.uniq_by(&PlaceSuggestion.key(&1.place))
    |> deduplicate(options)
    |> Enum.take(5)
    |> Enum.map(& &1.place)
  end

  @spec score(PlaceSuggestion.t(), keyword()) :: float()
  defdelegate score(place, options), to: SearchText

  @spec strong?([PlaceSuggestion.t()], keyword()) :: boolean()
  def strong?(places, options) do
    policy = SearchPolicy.for_purpose(options[:purpose] || :activity)

    (places != [] && SearchText.terms(options[:query], options[:city]) == []) ||
      Enum.any?(places, &(score(&1, options) >= 0.75 && policy.intent_match?(&1, options)))
  end

  @spec prefer_local([candidate()]) :: [candidate()]
  def prefer_local(candidates) do
    local? =
      Enum.any?(
        candidates,
        &(&1.score >= 0.75 && is_number(&1.place.distance) && &1.place.distance <= 25_000)
      )

    if local?,
      do: Enum.reject(candidates, &(is_number(&1.place.distance) && &1.place.distance > 25_000)),
      else: candidates
  end

  @spec within_best([candidate()], [String.t()], float()) :: [candidate()]
  def within_best([], _query, _tolerance), do: []
  def within_best(candidates, [], _tolerance), do: candidates

  def within_best(candidates, _query, tolerance) do
    best = candidates |> Enum.map(& &1.score) |> Enum.max()
    Enum.filter(candidates, &(&1.score >= best - tolerance))
  end

  @spec merge([PlaceSuggestion.t()], [PlaceSuggestion.t()], atom()) :: [PlaceSuggestion.t()]
  def merge(full, prefix, purpose) do
    policy = SearchPolicy.for_purpose(purpose)

    (full ++ prefix)
    |> Enum.with_index()
    |> Enum.sort_by(fn {suggestion, index} ->
      # Preserve provider relevance between places with similarly small importance scores.
      {name_priority, category_priority} = policy.legacy_priority(suggestion)

      {name_priority, SearchDistance.distant?(suggestion.distance), category_priority,
       -Float.round((suggestion.importance || 0) / 1, 2), -confidence_rank(suggestion.confidence),
       index}
    end)
    |> Enum.uniq_by(fn {suggestion, _index} -> PlaceSuggestion.key(suggestion) end)
    |> Enum.uniq_by(fn {suggestion, _index} -> display_key(suggestion) end)
    |> Enum.take(5)
    |> Enum.map(&elem(&1, 0))
  end

  defp rank_key(candidate, policy, options) do
    place = candidate.place

    {-candidate.score, SearchDistance.distant?(place.distance), policy.category_rank(place),
     language_rank(place, options[:language]), -(place.confidence || 0),
     -Float.round((place.importance || 0) / 1, 2), candidate.index}
  end

  defp language_rank(%{language: language}, language), do: 0
  defp language_rank(_, _), do: 1

  defp confidence_rank(value) when is_number(value) and value > 0, do: 1
  defp confidence_rank(_), do: 0

  defp display_key(suggestion) do
    if PlaceSuggestion.valid_point?(suggestion) do
      {suggestion.provider, String.downcase(suggestion.name), suggestion.kind, suggestion.lat,
       suggestion.lon}
    else
      PlaceSuggestion.key(suggestion)
    end
  end

  defp deduplicate(candidates, options) do
    Enum.reduce(candidates, [], fn candidate, kept ->
      if Enum.any?(kept, &same_entity?(&1.place, candidate.place, options)),
        do: kept,
        else: kept ++ [candidate]
    end)
  end

  defp same_entity?(left, right, options) do
    near? =
      is_number(right.lat) && is_number(right.lon) &&
        SearchDistance.with_distance(%{left | distance: nil}, {right.lat, right.lon}).distance <=
          40

    same_name? =
      SearchText.terms(left.name, options[:city]) == SearchText.terms(right.name, options[:city])

    same_point? = {left.lat, left.lon} == {right.lat, right.lon}

    same_category? =
      SearchCategories.identity(left.category) == SearchCategories.identity(right.category)

    near? &&
      ((same_name? && compatible?(left, right)) ||
         (same_point? && same_category? && SearchText.different_script?(left.name, right.name)))
  end

  defp compatible?(left, right),
    do:
      left.category in [nil, ""] || right.category in [nil, ""] ||
        SearchCategories.identity(left.category) == SearchCategories.identity(right.category)
end
