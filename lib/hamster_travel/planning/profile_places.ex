defmodule HamsterTravel.Planning.ProfilePlaces do
  @moduledoc false

  alias HamsterTravel.Geo
  alias HamsterTravel.Geo.{City, Country}
  alias HamsterTravel.Planning.{Destination, Trip}

  @type country_entry :: %{iso: String.t(), name: String.t(), days: pos_integer()}
  @type city_entry :: %{
          id: integer(),
          name: String.t(),
          country_iso: String.t(),
          country_name: String.t(),
          days: pos_integer()
        }
  @type rankings :: %{countries: [country_entry()], cities: [city_entry()]}

  @doc """
  Ranks places by distinct calendar days in completed-trip itineraries.
  Counts inclusive day ranges within each trip's duration, merging overlaps
  across destinations and trips. Manually visited places have no recorded days.
  """
  @spec build([Trip.t()], String.t(), pos_integer()) :: rankings()
  def build(trips, locale, limit \\ 5) do
    places = Enum.reduce(trips, %{countries: %{}, cities: %{}}, &accumulate_trip/2)

    %{
      countries: top_countries(places.countries, locale, limit),
      cities: top_cities(places.cities, locale, limit)
    }
  end

  defp accumulate_trip(%Trip{destinations: destinations} = trip, places)
       when is_list(destinations) do
    Enum.reduce(destinations, places, &accumulate_destination(&1, trip, &2))
  end

  defp accumulate_trip(_trip, places), do: places

  defp accumulate_destination(
         %Destination{city: %City{id: id, country: %Country{iso: iso} = country} = city} =
           destination,
         trip,
         places
       )
       when not is_nil(id) and is_binary(iso) do
    days = visit_days(trip, destination)

    if MapSet.size(days) == 0 do
      places
    else
      %{
        countries: add_place(places.countries, iso, country, days),
        cities: add_place(places.cities, id, city, days)
      }
    end
  end

  defp accumulate_destination(_destination, _trip, places), do: places

  defp visit_days(
         %Trip{start_date: %Date{} = date, duration: duration},
         %Destination{start_day: first, end_day: last}
       )
       when is_integer(duration) and duration > 0 and is_integer(first) and is_integer(last) do
    first = max(first, 0)
    last = min(last, duration - 1)
    start = Date.to_gregorian_days(date)

    if first <= last,
      do: MapSet.new(first..last, &(start + &1)),
      else: MapSet.new()
  end

  defp visit_days(_trip, _destination), do: MapSet.new()

  defp add_place(places, key, place, days) do
    Map.update(places, key, %{place: place, days: days}, fn existing ->
      %{existing | days: MapSet.union(existing.days, days)}
    end)
  end

  defp top_countries(countries, locale, limit) do
    countries
    |> Map.values()
    |> Enum.map(fn %{place: country, days: days} ->
      %{iso: country.iso, name: Geo.country_name(country, locale), days: MapSet.size(days)}
    end)
    |> Enum.sort_by(&{-&1.days, String.downcase(&1.name), &1.iso})
    |> Enum.take(limit)
  end

  defp top_cities(cities, locale, limit) do
    cities
    |> Map.values()
    |> Enum.map(fn %{place: city, days: days} ->
      %{
        id: city.id,
        name: Geo.city_name(city, locale),
        country_iso: city.country.iso,
        country_name: Geo.country_name(city.country, locale),
        days: MapSet.size(days)
      }
    end)
    |> Enum.sort_by(&{-&1.days, String.downcase(&1.name), &1.country_iso, &1.id})
    |> Enum.take(limit)
  end
end
