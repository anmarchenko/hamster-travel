defmodule HamsterTravel.Planning.MapExport.GoogleMaps do
  @moduledoc false

  use Gettext, backend: HamsterTravel.Utilities.Gettext

  alias HamsterTravel.Planning.MapExport

  @headers ~w(Name Latitude Longitude Address Group Day Order Date Description Website)

  @spec render(map()) :: {:ok, map()}
  def render(export) do
    files =
      export.entries
      |> Enum.group_by(&layer/1)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.flat_map(fn {layer, entries} ->
        entries
        |> Enum.chunk_every(2000)
        |> Enum.with_index(1)
        |> Enum.map(fn {chunk, number} -> {"#{layer}-#{number}.csv", csv(chunk)} end)
      end)

    files = files ++ [{"README.txt", instructions(export)}] ++ missing_file(export.missing)
    MapExport.archive(export, "-google-maps.zip", "application/zip", files)
  end

  defp layer(%{kind: "activity"}), do: "activities"
  defp layer(%{kind: "bookmark"}), do: "bookmarks"
  defp layer(_), do: "hotels-and-stations"

  defp missing_file([]), do: []
  defp missing_file(entries), do: [{"missing-locations.csv", csv(entries)}]

  defp csv(entries) do
    rows =
      Enum.map(entries, fn entry ->
        [
          entry.name,
          entry.lat,
          entry.lon,
          entry.address,
          entry.group,
          entry.day,
          entry.order,
          entry.date,
          entry.description,
          entry.link
        ]
      end)

    # UTF-8 BOM keeps international names readable when opening the files in spreadsheets.
    "\uFEFF" <>
      Enum.map_join([@headers | rows], "", fn row ->
        Enum.map_join(row, ",", &cell/1) <> "\r\n"
      end)
  end

  defp cell(value) when is_number(value), do: "\"#{value}\""

  defp cell(value) do
    text = to_string(value || "")
    text = if String.match?(text, ~r/^\s*[=+@-]/u), do: "'" <> text, else: text
    "\"" <> String.replace(text, "\"", "\"\"") <> "\""
  end

  defp instructions(export) do
    Enum.join(
      [
        export.name,
        gettext(
          "1. Unzip this download. On a computer, open https://www.google.com/mymaps and create one map."
        ),
        gettext(
          "2. Import each activities, bookmarks and hotels-and-stations CSV into its own layer."
        ),
        gettext("3. Choose Latitude and Longitude for positions, and Name for marker titles."),
        gettext(
          "4. In each layer's style settings, choose Group to color activities by day and other pins by type."
        ),
        gettext(
          "5. On iPhone, open Google Maps > You > Maps and select this map using the same Google account."
        ),
        gettext(
          "Each CSV contains up to 2,000 places. My Maps supports 10 layers per map; use another map for additional files."
        ),
        gettext("Places without coordinates: %{count}. See missing-locations.csv when included.",
          count: length(export.missing)
        ),
        gettext(
          "These files contain a snapshot. Replace old layers when importing an updated trip."
        ),
        gettext(
          "After the trip, delete the whole map from My Maps to remove all its pins together."
        )
      ],
      "\n\n"
    ) <> "\n"
  end
end
