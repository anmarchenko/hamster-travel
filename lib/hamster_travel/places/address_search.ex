defmodule HamsterTravel.Places.AddressSearch do
  @moduledoc "Address autocomplete and consistency checks for parsed house numbers and postcodes."
  @behaviour HamsterTravel.Places.SearchPolicy

  alias HamsterTravel.Places.{SearchQueries, SearchRanking}

  @impl true
  def search(query, options, client),
    do: client.request.("autocomplete", query, Keyword.put(options, :mode, :address))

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
  def allowed?(_place, _purpose), do: true

  @impl true
  def relevant?(_candidate, [], _options), do: true
  def relevant?(candidate, _query, _options), do: candidate.score >= 0.45

  @impl true
  def intent_match?(_place, _options), do: true

  @impl true
  def shortlist(candidates, query, _options) do
    candidates
    |> SearchRanking.prefer_local()
    |> SearchRanking.within_best(query, if(length(query) == 1, do: 0.2, else: 0.13))
  end

  @impl true
  def category_rank(place), do: if(place.category in [nil, ""], do: 1, else: 0)

  @spec match_response(term(), String.t(), keyword()) :: term()
  def match_response(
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

  def match_response(response, _, _), do: response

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
end
