defmodule HamsterTravel.Places.SearchCategories do
  @moduledoc false

  alias HamsterTravel.Places.PlaceSuggestion

  @spec list(String.t() | nil) :: [String.t()]
  def list(category),
    do: (category || "") |> String.split(";", trim: true) |> Enum.map(&String.trim/1)

  @spec matches?(String.t(), [String.t()]) :: boolean()
  def matches?(category, prefixes),
    do: Enum.any?(prefixes, &(category == &1 || String.starts_with?(category, &1 <> ".")))

  @spec visitor?(PlaceSuggestion.t() | [String.t()]) :: boolean()
  def visitor?(%{category: category}), do: category |> list() |> visitor?()

  def visitor?(categories) when is_list(categories) do
    categories
    |> Enum.any?(
      &String.starts_with?(String.trim(&1), [
        "tourism",
        "entertainment",
        "leisure",
        "natural",
        "heritage"
      ])
    )
  end

  @spec identity(String.t() | nil) :: String.t() | [String.t()]
  def identity(category) do
    values = (category || "") |> String.split(";", trim: true)

    Enum.find(
      [
        "accommodation",
        "entertainment.museum",
        "entertainment.culture",
        "leisure.park",
        "tourism.sights.castle",
        "public_transport.train",
        "public_transport.bus",
        "public_transport.ferry",
        "airport"
      ],
      fn root -> Enum.any?(values, &String.starts_with?(&1, root)) end
    ) || Enum.sort(values)
  end
end
