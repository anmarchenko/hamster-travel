defmodule HamsterTravelWeb.JournalLive.Book do
  @moduledoc "Personal travel volumes built from dated trip records and private entries."
  use HamsterTravelWeb, :html

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning.JournalArt
  alias HamsterTravelWeb.AtlasLive.{Cover, Soul}
  alias HamsterTravelWeb.Cldr

  def destinations(trip), do: Enum.sort_by(trip.destinations, &{&1.start_day, &1.end_day, &1.id})

  def countries(trip) do
    trip |> destinations() |> Enum.map(& &1.city.country) |> Enum.uniq_by(& &1.iso)
  end

  def document(%{journal: nil}), do: %{}
  def document(trip), do: localize(trip.journal.document)

  defp localize(%{"en" => en} = text),
    do: text[Gettext.get_locale(HamsterTravel.Utilities.Gettext)] || en

  defp localize(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {key, localize(value)} end)

  defp localize(list) when is_list(list), do: Enum.map(list, &localize/1)
  defp localize(value), do: value

  def art(_, nil), do: nil

  def art(trip, name) do
    if key = trip.journal.illustrations[name], do: JournalArt.src(key)
  end

  def cover(trip) do
    case countries(trip) do
      [country | _] -> {Cover.scene(country.iso), Cover.style(%{country: country})}
      [] -> {"islands", "--cloth: #235154; --sky: #e8dfc7"}
    end
  end

  attr :trip, :any, required: true
  attr :number, :integer, required: true

  def volume(assigns) do
    {scene, style} = cover(assigns.trip)
    doc = document(assigns.trip)
    image = art(assigns.trip, doc["cover"]) || ~p"/images/atlas/#{scene <> ".svg"}"

    assigns =
      assign(assigns, style: style, title: doc["title"] || assigns.trip.name, image: image)

    ~H"""
    <div class="journal-cover" style={@style}>
      <span>{gettext("Vol. %{number}", number: @number)}</span>
      <strong>{@title}</strong>
      <div class="journal-window">
        <img src={@image} loading="lazy" alt="" />
      </div>
      <span>{@trip.start_date.year}</span>
    </div>
    """
  end

  def pages(trip) do
    doc = document(trip)
    first = %{key: "route", title: gettext("Route"), kind: :route, data: doc["opening"] || %{}}
    photos = photos_by_day(trip)
    days = Map.new(doc["days"] || [], &{&1["day_index"], &1})
    extra = Enum.group_by(doc["discoveries"] || [], & &1["day_index"])
    names = Map.new(doc["discoveries"] || [], &{&1["key"], &1["title"]})

    [
      first
      | Enum.flat_map(0..(trip.duration - 1), fn index ->
          page = day(trip, index, days[index] || %{}, names)

          discoveries =
            for d <- extra[index] || [],
                do: %{key: d["key"], title: d["title"], kind: :discovery, data: d}

          [page | pictures(page, photos[index] || []) ++ discoveries]
        end)
    ]
  end

  defp pictures(day, photos) do
    photos
    |> Enum.chunk_every(2)
    |> Enum.with_index(fn pair, i ->
      %{
        key: "photos-#{day.index + 1}-#{i + 1}",
        title: gettext("Photos") <> " · " <> day.date <> " · #{i + 1}",
        kind: :photos,
        photos: pair,
        date: day.date
      }
    end)
  end

  defp day(trip, index, data, names) do
    stops = Enum.filter(destinations(trip), &(index in &1.start_day..&1.end_day))
    place = data["place"] || Enum.map_join(stops, " → ", &Geo.city_name(&1.city))
    activities = Enum.filter(trip.activities, &(&1.day_index == index))

    transfers =
      trip.transfers
      |> Enum.filter(&(&1.day_index == index))
      |> Enum.sort_by(& &1.departure_time, DateTime)

    {flights, others} = Enum.split_with(transfers, &(&1.transport_mode == "flight"))
    stays = for a <- trip.accommodations, a.start_day == index, do: a.name
    labels = Enum.map(activities, & &1.name)

    title = heading(labels, transfers, stays, place, trip.name)
    heading = data["title"] || title
    date = date(trip, index)
    plan = labels ++ Enum.map(others, &transfer_name/1) ++ stays

    %{
      key: "day-#{index + 1}",
      kind: :day,
      date: date,
      index: index,
      title: date <> " · " <> heading,
      heading: heading,
      place: place,
      data: data,
      stops: if(data["show_plan"] == false, do: [], else: plan -- [title, data["caption"]]),
      flights:
        Enum.map(flights, &%{time: Cldr.format_time(&1.departure_time), route: transfer_name(&1)}),
      link: names[data["link"]],
      excerpt: if(data["show_excerpt"] != false, do: excerpt(List.first(activities))),
      detail: if(data == %{}, do: detail(stops, index))
    }
  end

  defp heading([name | _], _, _, _, _), do: name
  defp heading(_, [transfer | _], _, _, _), do: transfer_name(transfer)
  defp heading(_, _, [stay | _], _, _), do: stay
  defp heading(_, _, _, "", name), do: name
  defp heading(_, _, _, place, _), do: place

  defp detail([], _), do: nil

  defp detail([stop | _], index) do
    country = stop.city.country

    with %{} = detail <- Soul.journal_detail(country.iso, index - stop.start_day),
         do: Map.put(detail, :country, country)
  end

  defp excerpt(%{description: text}) when is_binary(text) do
    text
    |> String.split(~r{</p>|<br\s*/?>|\n}i)
    |> Enum.map(&String.trim(HtmlSanitizeEx.strip_tags(&1)))
    |> Enum.reject(&(&1 == ""))
    |> List.last("")
    |> then(fn line ->
      if String.length(line) in 10..145 and not String.contains?(line, ["http", "&", "→"]),
        do: line
    end)
  end

  defp excerpt(_), do: nil

  defp transfer_name(t) do
    [Geo.city_name(t.departure_city), Geo.city_name(t.arrival_city)] |> Enum.join(" → ")
  end

  defp photos_by_day(trip) do
    entities =
      Enum.concat([
        Enum.map(trip.activities, &{{:activity_id, &1.id}, {&1.day_index, &1.name, "activity"}}),
        Enum.map(
          trip.accommodations,
          &{{:accommodation_id, &1.id}, {&1.start_day, &1.name, "accommodation"}}
        ),
        Enum.map(
          trip.transfers,
          &{{:transfer_id, &1.id}, {&1.day_index, transfer_name(&1), "transfer"}}
        )
      ])
      |> Map.new()

    for p <- trip.photos,
        key <- [:activity_id, :accommodation_id, :transfer_id],
        id = Map.get(p, key),
        {day, label, type} = Map.fetch!(entities, {key, id}) do
      %{photo: p, day: day, label: label, type: type, entity_id: id}
    end
    |> Enum.group_by(& &1.day)
  end

  def date(trip, index),
    do: Cldr.Date.to_string!(Date.add(trip.start_date, index), format: "d MMMM")
end
