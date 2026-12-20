defmodule HamsterTravel.Places.SearchQueries do
  @moduledoc false

  alias HamsterTravel.Places.SearchPolicy

  @descriptors ~r/\b(?:station|railway|train|bus|coach|ferry|terminal|port|the|gare|bahnhof|estación|estacao|estação|вокзал|станция)\b/iu

  @spec fallbacks(String.t(), atom(), keyword()) :: [{String.t(), keyword()}]
  def fallbacks(query, purpose, options) do
    shortened = SearchPolicy.for_purpose(purpose).simplify_query(query, options[:city])
    qualified = if options[:city], do: shortened <> ", " <> options[:city], else: shortened
    unbiassed = options |> Keyword.put(:bias, nil) |> Keyword.put(:city, nil)

    scoped = if shortened == String.trim(query), do: [], else: [{qualified, options}]

    (scoped ++ [{query, unbiassed}, {shortened, unbiassed}])
    |> Enum.reject(fn {text, _} -> String.length(text) < 3 || String.length(text) > 256 end)
    |> Enum.uniq()
    |> Enum.take(2)
  end

  @spec simplify(String.t(), String.t() | nil, Regex.t()) :: String.t()
  def simplify(query, city, regex \\ @descriptors) do
    query = without_parentheses(query)
    query = if city, do: String.replace(query, ~r/#{Regex.escape(city)}/iu, " "), else: query

    simplified =
      query |> String.replace(regex, " ") |> String.replace(~r/[\s,]+/u, " ") |> String.trim()

    if String.length(simplified) >= 3, do: simplified, else: String.trim(query)
  end

  @spec without_parentheses(String.t()) :: String.t()
  def without_parentheses(query), do: String.replace(query, ~r/\([^)]*\)/u, " ")

  @spec city_in_query?(String.t(), String.t()) :: boolean()
  def city_in_query?(query, city),
    do: String.contains?(String.downcase(query), String.downcase(city))

  @spec contextual(String.t(), keyword()) :: String.t()
  def contextual(query, options) do
    city = options[:city]
    policy = SearchPolicy.for_purpose(options[:purpose] || :activity)

    if options[:mode] == :place && is_binary(city) && String.trim(city) != "" &&
         !policy.city_in_query?(query, city) do
      qualified = "#{query}, #{String.trim(city)}"
      if String.length(qualified) <= 256, do: qualified, else: query
    else
      query
    end
  end
end
