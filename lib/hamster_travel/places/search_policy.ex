defmodule HamsterTravel.Places.SearchPolicy do
  @moduledoc "Internal contract for each search type's request flow and relevance rules."

  alias HamsterTravel.Places.{
    ActivitySearch,
    AddressSearch,
    HotelSearch,
    PlaceSuggestion,
    SearchPipeline,
    SearchRanking,
    StationSearch
  }

  @callback search(String.t(), keyword(), SearchPipeline.client()) :: SearchPipeline.result()
  @callback prepare_query(String.t(), keyword()) :: {String.t(), keyword()}
  @callback simplify_query(String.t(), String.t() | nil) :: String.t()
  @callback city_in_query?(String.t(), String.t()) :: boolean()
  @callback allowed?(PlaceSuggestion.t(), atom()) :: boolean()
  @callback relevant?(SearchRanking.candidate(), [String.t()], keyword()) :: boolean()
  @callback intent_match?(PlaceSuggestion.t(), keyword()) :: boolean()
  @callback shortlist([SearchRanking.candidate()], [String.t()], keyword()) :: [
              SearchRanking.candidate()
            ]
  @callback category_rank(PlaceSuggestion.t()) :: integer()
  @callback legacy_priority(PlaceSuggestion.t()) :: {number(), integer()}
  @callback alias_threshold() :: float()

  @spec for_purpose(atom()) :: module()
  def for_purpose(:activity), do: ActivitySearch
  def for_purpose(:accommodation), do: HotelSearch
  def for_purpose(:address), do: AddressSearch

  def for_purpose(purpose)
      when purpose in [:airport, :train_station, :bus_station, :ferry_terminal, :transfer],
      do: StationSearch
end
