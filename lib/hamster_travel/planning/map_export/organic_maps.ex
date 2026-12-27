defmodule HamsterTravel.Planning.MapExport.OrganicMaps do
  @moduledoc false

  alias HamsterTravel.Planning.MapExport

  @spec render(map()) :: {:ok, map()}
  def render(export) do
    colors = export.entries |> Enum.map(& &1.color) |> Enum.uniq()

    kml =
      IO.iodata_to_binary([
        ~s(<?xml version="1.0" encoding="UTF-8"?>\n),
        ~s(<kml xmlns="http://www.opengis.net/kml/2.2"><Document>\n),
        tag("name", export.name),
        Enum.map(colors, &style/1),
        Enum.map(export.entries, &placemark/1),
        "</Document></kml>\n"
      ])

    MapExport.archive(export, "-organic-maps.kmz", "application/vnd.google-earth.kmz", [
      {"doc.kml", kml}
    ])
  end

  defp placemark(entry) do
    description =
      [entry.group, entry.date, entry.address, entry.description, entry.link]
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.join("\n\n")

    [
      "<Placemark>\n",
      tag("name", name(entry)),
      tag("description", description),
      tag("styleUrl", "#placemark-#{entry.color}"),
      "<ExtendedData>",
      data("Type", entry.kind),
      data("Day", entry.day),
      data("Order", entry.order),
      "</ExtendedData>\n<Point>",
      tag("coordinates", "#{entry.lon},#{entry.lat},0"),
      "</Point></Placemark>\n"
    ]
  end

  defp name(%{kind: "activity"} = entry),
    do: "D#{pad(entry.day)} · #{pad(entry.order)} · #{entry.name}"

  defp name(entry), do: entry.name
  defp pad(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")

  # Organic Maps recognizes these predefined style identifiers on iOS and Android.
  defp style(color) do
    [
      ~s(<Style id="placemark-#{color}"><IconStyle><Icon>),
      tag("href", "https://omaps.app/placemarks/placemark-#{color}.png"),
      "</Icon></IconStyle></Style>\n"
    ]
  end

  defp data(_name, nil), do: []

  defp data(name, value),
    do: [~s(<Data name="#{name}">), tag("value", to_string(value)), "</Data>"]

  defp tag(name, value), do: ["<", name, ">", escape(value), "</", name, ">\n"]

  defp escape(text) do
    text
    |> String.replace(
      ~r/[^\x09\x0A\x0D\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u,
      ""
    )
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end
end
