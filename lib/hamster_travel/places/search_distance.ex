defmodule HamsterTravel.Places.SearchDistance do
  @moduledoc false

  alias HamsterTravel.Places.PlaceSuggestion

  @spec distant?(number() | nil) :: boolean()
  def distant?(distance), do: is_number(distance) && distance > 50_000

  @spec with_distance(PlaceSuggestion.t(), {number(), number()} | nil) :: PlaceSuggestion.t()
  def with_distance(%{distance: value} = place, _) when is_number(value), do: place

  def with_distance(%{lat: lat, lon: lon} = place, {origin_lat, origin_lon})
      when is_number(lat) and is_number(lon) do
    radians = :math.pi() / 180
    delta_lat = (lat - origin_lat) * radians
    delta_lon = (lon - origin_lon) * radians

    value =
      :math.pow(:math.sin(delta_lat / 2), 2) +
        :math.cos(lat * radians) * :math.cos(origin_lat * radians) *
          :math.pow(:math.sin(delta_lon / 2), 2)

    %{place | distance: 12_742_000 * :math.asin(:math.sqrt(min(value, 1.0)))}
  end

  def with_distance(place, _), do: place
end
