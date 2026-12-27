defmodule HamsterTravel.Places.PlaceSearch do
  @moduledoc "Provider contract for optional place and address suggestions."

  alias HamsterTravel.Places.{PlaceDetails, PlaceSuggestion}

  @type error :: :unavailable | :rate_limited | :invalid_query | :provider_error
  @callback available?() :: boolean()
  @callback suggest_places(String.t(), keyword()) ::
              {:ok, [PlaceSuggestion.t()]} | {:error, error()}
  @callback search_places(String.t(), keyword()) ::
              {:ok, [PlaceSuggestion.t()]} | {:error, error()}
  @callback suggest_addresses(String.t(), keyword()) ::
              {:ok, [PlaceSuggestion.t()]} | {:error, error()}
  @callback place_details(String.t(), keyword()) :: {:ok, PlaceDetails.t()} | {:error, error()}
  @callback map_place_details(map(), keyword()) :: {:ok, PlaceDetails.t()} | {:error, error()}
  @callback nearby_places([String.t()], map(), keyword()) ::
              {:ok, [PlaceSuggestion.t()]} | {:error, error()}
  @optional_callbacks map_place_details: 2, nearby_places: 3
end
