defmodule HamsterTravel.Planning.ProfileHistory do
  @moduledoc false

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravel.Planning.Trip

  @type trip_year :: %{
          year: integer(),
          total: non_neg_integer(),
          countries: [%{iso: String.t() | nil, name: String.t() | nil, count: pos_integer()}]
        }

  @doc """
  Counts completed trips by start year, assigning each trip to its main country.
  Uses unique itinerary days to choose the country and ISO code to break ties.
  Trips without countries are retained in an unspecified-country group.
  """
  @spec build([Trip.t()], String.t()) :: [trip_year()]
  def build(trips, locale) do
    trips
    |> Enum.reject(&is_nil(&1.start_date))
    |> Enum.group_by(& &1.start_date.year)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {year, trips} ->
      countries =
        trips
        |> Enum.map(&main_country(&1, locale))
        |> Enum.group_by(& &1.iso)
        |> Enum.map(fn {_iso, countries} -> Map.put(hd(countries), :count, length(countries)) end)
        |> Enum.sort_by(&{-&1.count, &1.iso || ""})

      %{year: year, total: length(trips), countries: countries}
    end)
  end

  defp main_country(trip, locale) do
    case trip |> Planning.countries_by_trip_days() |> List.first() do
      nil -> %{iso: nil, name: nil}
      country -> %{iso: country.iso, name: Geo.country_name(country, locale)}
    end
  end
end
