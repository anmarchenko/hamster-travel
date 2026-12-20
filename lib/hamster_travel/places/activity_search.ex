defmodule HamsterTravel.Places.ActivitySearch do
  @moduledoc "Activity search: visitor intent, named businesses and infrastructure filtering."
  @behaviour HamsterTravel.Places.SearchPolicy

  alias HamsterTravel.Places.{
    SearchCategories,
    SearchPipeline,
    SearchQueries,
    SearchRanking,
    SearchText
  }

  @lodging_and_stations ~w(accommodation airport public_transport.train public_transport.subway
    public_transport.light_rail public_transport.monorail public_transport.platform)
  @infrastructure ~w(public_transport rental.bicycle parking highway)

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
  def simplify_query(query, city), do: SearchQueries.simplify(query, city)

  @impl true
  def legacy_priority(_place), do: {0, 0}

  @impl true
  def alias_threshold, do: 0.5

  @impl true
  def allowed?(suggestion, _purpose) do
    categories =
      (suggestion.category || "") |> String.downcase() |> SearchCategories.list()

    unclassified? = Enum.all?(categories, &(&1 in ["building", "building.transportation"]))

    infrastructure? =
      Enum.any?(categories, &SearchCategories.matches?(&1, @infrastructure)) &&
        !SearchCategories.visitor?(categories)

    lodging_or_station? =
      Enum.any?(categories, &SearchCategories.matches?(&1, @lodging_and_stations))

    !lodging_or_station? && !infrastructure? &&
      !(unclassified? && accommodation_or_station_name?(suggestion.name))
  end

  @impl true
  def relevant?(candidate, [], options), do: intent_match?(candidate.place, options)

  def relevant?(candidate, _query, options),
    do: candidate.score >= 0.45 && intent_match?(candidate.place, options)

  @impl true
  def intent_match?(place, options) do
    words = SearchText.normalize(options[:query]) |> String.split()

    visiting? =
      Enum.any?(
        words,
        &(&1 in (SearchText.descriptors() ++ ~w(museum museums temple shrine tower monument)))
      )

    commerce? = Enum.any?(words, &(&1 in ~w(cafe restaurant bar shop store pharmacy tickets)))
    !visiting? || commerce? || SearchCategories.visitor?(place) || place.category in [nil, ""]
  end

  @impl true
  def shortlist(candidates, query, _options) do
    candidates = SearchRanking.prefer_local(candidates)

    strong_visitor? =
      query != [] &&
        Enum.any?(candidates, &(&1.score >= 0.9 && SearchCategories.visitor?(&1.place)))

    candidates
    |> SearchRanking.within_best(query, if(length(query) == 1, do: 0.2, else: 0.13))
    |> Enum.filter(&(!strong_visitor? || SearchCategories.visitor?(&1.place)))
  end

  @impl true
  def category_rank(place), do: if(SearchCategories.visitor?(place), do: 0, else: 1)

  # Search responses sometimes omit categories. Use the supported display names as a fallback;
  # an explicitly categorized museum, restaurant, or shop keeps its category's meaning.
  defp accommodation_or_station_name?(name) do
    patterns = [
      ~r/\b(?:hotel|hostel|motel|airport|airfield|aerodrome)\b/iu,
      ~r/\bstation(?:\s*$|\s*;|\s+(?:exit|entrance|platform|terminal)\b)/iu,
      ~r/(?:^|\s)(?:аэропорт|аэродром|отель|гостиница|хостел|мотель|вокзал)(?:\s|$|[;,.])/iu,
      ~r/(?:^|\s)станция\s+метро(?:\s|$)/iu
    ]

    Enum.any?(patterns, &Regex.match?(&1, name))
  end
end
