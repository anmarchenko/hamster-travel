defmodule HamsterTravel.Planning.MapExport do
  @moduledoc false

  use Gettext, backend: HamsterTravel.Utilities.Gettext

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.MapExport.{GoogleMaps, OrganicMaps}

  @colors ~w(purple blue teal brown deeporange deeppurple lightblue green)

  @spec build(Planning.Trip.t()) :: map()
  def build(trip) do
    entries = activities(trip) ++ bookmarks(trip) ++ hotels(trip) ++ stations(trip)
    {located, missing} = Enum.split_with(entries, &located?/1)
    %{name: trip.name, slug: trip.slug, entries: located, missing: missing}
  end

  @spec download(Planning.Trip.t(), String.t()) :: {:ok, map()} | {:error, atom()}
  def download(trip, format) when format in ~w(organic-maps google-maps) do
    export = build(trip)

    if export.entries == [] do
      {:error, :no_coordinates}
    else
      case format do
        "organic-maps" -> OrganicMaps.render(export)
        "google-maps" -> GoogleMaps.render(export)
      end
    end
  end

  def download(_trip, _format), do: {:error, :unknown_format}

  @spec archive(map(), String.t(), String.t(), [{String.t(), binary()}]) :: {:ok, map()}
  def archive(export, suffix, content_type, files) do
    filename = export.slug <> suffix

    {:ok, {_, data}} =
      :zip.create(
        ~c"export.zip",
        Enum.map(files, fn {name, data} ->
          {String.to_charlist(name), data}
        end),
        [:memory]
      )

    {:ok, %{filename: filename, content_type: content_type, data: data}}
  end

  defp activities(trip) do
    for day <- 0..(trip.duration - 1),
        {activity, order} <- Enum.with_index(Planning.activities_for_day(day, trip.activities), 1) do
      entry(activity.name, activity.location, %{
        kind: "activity",
        group: gettext("Day %{day}", day: day + 1),
        day: day + 1,
        order: order,
        date: date(trip, day),
        color: Enum.at(@colors, rem(day, length(@colors))),
        description: rich_text(activity.description),
        link: activity.link
      })
    end
  end

  defp bookmarks(trip) do
    trip.bookmarked_places
    |> Enum.sort_by(& &1.id)
    |> Enum.map(fn place ->
      entry(place.name, place.location, %{
        kind: "bookmark",
        group: gettext("Bookmarked places"),
        color: "orange",
        description: place.description
      })
    end)
  end

  defp hotels(trip) do
    trip.accommodations
    |> Enum.sort_by(&{&1.start_day, &1.id})
    |> Enum.map(fn hotel ->
      entry(hotel.name, hotel.location, %{
        kind: "hotel",
        group: gettext("Hotels"),
        color: "pink",
        description:
          Enum.join(
            Enum.reject(
              [
                gettext("Check-in: %{day}", day: day_label(trip, hotel.start_day)),
                gettext("Check-out: %{day}", day: day_label(trip, hotel.end_day + 1)),
                rich_text(hotel.note)
              ],
              &(&1 in [nil, ""])
            ),
            "\n"
          ),
        link: hotel.link
      })
    end)
  end

  defp stations(trip) do
    cities = MapSet.new(trip.destinations, & &1.city_id)

    trip.transfers
    |> Enum.sort_by(&{&1.day_index, &1.id})
    |> Enum.flat_map(fn transfer ->
      for endpoint <- [:departure, :arrival],
          MapSet.member?(cities, Map.get(transfer, :"#{endpoint}_city_id")),
          name = Map.get(transfer, :"#{endpoint}_station"),
          is_binary(name) && String.trim(name) != "" do
        entry(name, Map.get(transfer, :"#{endpoint}_location"), %{
          kind: "station",
          group: gettext("Stations"),
          color: "bluegray"
        })
      end
    end)
    |> Enum.uniq_by(&station_key/1)
  end

  defp station_key(%{lat: lat, lon: lon} = entry) when is_number(lat) and is_number(lon),
    do:
      {String.downcase(String.trim(entry.name)), Float.round(lat / 1, 6), Float.round(lon / 1, 6)}

  defp station_key(entry), do: {String.downcase(String.trim(entry.name)), entry.address}

  defp entry(name, location, fields) do
    Map.merge(
      %{
        name: name,
        address: location && location.address,
        lat: location && location.lat,
        lon: location && location.lon,
        description: nil,
        link: nil,
        day: nil,
        order: nil,
        date: nil
      },
      fields
    )
  end

  defp located?(%{lat: lat, lon: lon}),
    do: is_number(lat) && is_number(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180

  defp date(%{start_date: %Date{} = start}, day), do: start |> Date.add(day) |> Date.to_iso8601()
  defp date(_, _), do: nil

  defp day_label(trip, day), do: date(trip, day) || gettext("Day %{day}", day: day + 1)

  defp rich_text(nil), do: nil

  defp rich_text(text) do
    fragment = text |> Floki.parse_fragment!() |> Floki.filter_out("script, style")
    links = fragment |> Floki.find("a[href]") |> Floki.attribute("href") |> Enum.uniq()
    Enum.join([Floki.text(fragment, sep: "\n") | links], "\n") |> String.trim()
  end
end
