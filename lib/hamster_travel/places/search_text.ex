defmodule HamsterTravel.Places.SearchText do
  @moduledoc false

  alias HamsterTravel.Places.PlaceSuggestion

  @generic ~w(the a an of and at by in de del la le el di da do dos du der die das hotel hotels motel
    hostel hostels resort resorts ryokan luxury apartments apartment collection select premium
    station railway train bus coach terminal ferry airport international museum museums)
  @descriptors ~w(garden gardens jardin park gallery exhibition exhibitions port gare bahnhof estacion estacao
    вокзал станция музей сад)

  @spec score(PlaceSuggestion.t(), keyword()) :: float()
  def score(place, options),
    do: name_score(place, terms(options[:query], options[:city]), options)

  @spec descriptors() :: [String.t()]
  def descriptors, do: @descriptors

  defp name_score(place, query, options) do
    if String.upcase(String.trim(options[:query])) in place.airport_codes do
      1.0
    else
      names = [place.name | place.aliases ++ parenthetical_names(place.name)]
      names |> Enum.map(&score(query, terms(&1, options[:city]), place.confidence)) |> Enum.max()
    end
  end

  defp score([], _name, confidence), do: confidence || 0.0
  defp score(_query, [], _confidence), do: 0.0

  defp score(query, name, confidence) do
    cond do
      Enum.join(query) == Enum.join(name) -> 1.0
      different_script?(Enum.join(query), Enum.join(name)) -> confidence || 0.5
      true -> token_score(query, name)
    end
  end

  defp token_score(query, name) do
    matches = Enum.count(query, fn word -> Enum.any?(name, &word_match?(word, &1)) end)
    coverage = matches / length(query)
    precision = min(matches / length(name), 1.0)
    0.85 * coverage + 0.15 * precision
  end

  defp word_match?(word, word), do: true
  defp word_match?(word, name), do: String.length(word) >= 3 && String.starts_with?(name, word)

  @spec different_script?(String.t(), String.t()) :: boolean()
  def different_script?(query, name), do: script(query) != script(name)

  defp script(text) do
    cond do
      Regex.match?(~r/\p{Latin}/u, text) -> :latin
      Regex.match?(~r/\p{Cyrillic}/u, text) -> :cyrillic
      true -> :other
    end
  end

  @spec terms(String.t() | nil, String.t() | nil) :: [String.t()]
  def terms(text, city) do
    city_terms = normalize(city) |> String.split()

    meaningful =
      String.replace(text || "", ~r/\([^)]*\)/u, " ")
      |> normalize()
      |> String.split()
      |> Enum.reject(&(&1 in @generic || &1 in @descriptors))
      |> Enum.uniq()

    case Enum.reject(meaningful, &(&1 in city_terms)) do
      [] -> meaningful
      terms -> terms
    end
  end

  @spec normalize(String.t() | nil) :: String.t()
  def normalize(nil), do: ""

  def normalize(text) do
    text
    |> String.replace(~r/(?<=\p{Ll})(?=\p{Lu})|(?<=\p{L})(?=\p{N})|(?<=\p{N})(?=\p{L})/u, " ")
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/[^\p{L}\p{N}]+/u, " ")
    |> String.trim()
  end

  defp parenthetical_names(name) do
    ~r/\(([^)]+)\)/u |> Regex.scan(name, capture: :all_but_first) |> List.flatten()
  end
end
