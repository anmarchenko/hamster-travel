defmodule HamsterTravel.Planning.MapExportTest do
  use ExUnit.Case, async: true

  import SweetXml

  alias HamsterTravel.Planning

  alias HamsterTravel.Planning.{
    Accommodation,
    Activity,
    BookmarkedPlace,
    Destination,
    Location,
    Transfer,
    Trip
  }

  defp trip do
    %Trip{
      name: "Kyoto & Osaka <holiday>",
      slug: "kyoto-osaka",
      duration: 3,
      start_date: ~D[2027-05-01],
      activities: [
        %Activity{
          id: 1,
          name: "清水寺",
          day_index: 0,
          rank: 2,
          location: point(34.99, 135.78),
          description:
            "<p>Open 06:00–18:00.</p><p>Bring water &amp; snacks.</p><a href=\"https://example.com/intro\">Introduction</a>"
        },
        %Activity{id: 2, name: "First stop", day_index: 0, rank: 1, location: point(35.0, 135.7)},
        %Activity{
          id: 3,
          name: "Osaka castle",
          day_index: 1,
          rank: 1,
          location: point(34.68, 135.52)
        },
        %Activity{id: 4, name: "Decide later", day_index: 2, rank: 1, location: nil}
      ],
      bookmarked_places: [
        %BookmarkedPlace{
          id: 1,
          name: "Coffee, \"small\" & good",
          description: "Mo–Fr 08:00–18:00\nTry the cake.",
          location: point(35.01, 135.71)
        }
      ],
      accommodations: [
        %Accommodation{
          id: 1,
          name: "Kyoto hotel",
          start_day: 0,
          end_day: 1,
          location: point(35.02, 135.72),
          note: "<p>Booking confirmed.</p>"
        }
      ],
      destinations: [%Destination{city_id: 1}, %Destination{city_id: 2}],
      transfers: [
        %Transfer{
          id: 1,
          day_index: 0,
          departure_city_id: 3,
          arrival_city_id: 1,
          departure_station: "Home airport",
          arrival_station: "Kyoto station",
          departure_location: point(52.0, 13.0),
          arrival_location: point(34.98, 135.76)
        },
        %Transfer{
          id: 2,
          day_index: 1,
          departure_city_id: 1,
          arrival_city_id: 2,
          departure_station: "Kyoto station",
          arrival_station: "Osaka station",
          departure_location: point(34.98, 135.76),
          arrival_location: point(34.7, 135.49)
        }
      ]
    }
  end

  defp point(lat, lon), do: %Location{lat: lat, lon: lon, address: "Street & square <1>"}

  defp files(file),
    do:
      file.data
      |> :zip.extract([:memory])
      |> elem(1)
      |> Map.new(fn {name, data} -> {List.to_string(name), data} end)

  test "KMZ imports as one named list with ordered daily stops, notes and compatible preset colors" do
    assert {:ok, file} = Planning.export_map(trip(), "organic-maps")
    assert file.filename == "kyoto-osaka-organic-maps.kmz"
    assert file.content_type == "application/vnd.google-earth.kmz"
    assert %{"doc.kml" => xml} = files(file)
    assert map_size(files(file)) == 1
    assert xpath(xml, ~x"count(//Document)"i) == 1
    assert xpath(xml, ~x"//Document/name/text()"s) == trip().name
    assert xpath(xml, ~x"//Folder"l) == []

    assert xpath(xml, ~x"//Placemark/name/text()"ls) == [
             "D01 · 01 · First stop",
             "D01 · 02 · 清水寺",
             "D02 · 01 · Osaka castle",
             "Coffee, \"small\" & good",
             "Kyoto hotel",
             "Kyoto station",
             "Osaka station"
           ]

    assert xpath(xml, ~x"//Placemark/styleUrl/text()"ls) ==
             ~w(#placemark-purple #placemark-purple #placemark-blue #placemark-orange #placemark-pink #placemark-bluegray #placemark-bluegray)

    assert xpath(xml, ~x"//Placemark[2]/Point/coordinates/text()"s) == "135.78,34.99,0"
    assert xpath(xml, ~x"//Placemark[2]/description/text()"s) =~ "Bring water & snacks."
    assert xpath(xml, ~x"//Placemark[2]/description/text()"s) =~ "https://example.com/intro"

    assert xpath(xml, ~x"//Placemark[4]/description/text()"s) =~
             "Mo–Fr 08:00–18:00\nTry the cake."

    assert xpath(xml, ~x"//Placemark[5]/description/text()"s) =~ "Check-out: 2027-05-03"
    refute xml =~ "Home airport"
    refute xml =~ "Decide later"
    refute xml =~ "<script"
  end

  test "preview keeps all unlocated records visible and preserves daily numbering" do
    preview = Planning.map_export(trip())
    assert length(preview.entries) == 7
    assert [%{name: "Decide later", group: "Day 3"}] = preview.missing
    assert Enum.count(preview.entries, &(&1.kind == "station")) == 2
    assert Enum.count(preview.entries, &(&1.kind == "hotel")) == 1
  end

  test "Google archive includes separate import layers, escaped UTF-8 CSV and missing-place report" do
    assert {:ok, file} = Planning.export_map(trip(), "google-maps")
    files = files(file)

    assert Enum.sort(Map.keys(files)) ==
             ~w(README.txt activities-1.csv bookmarks-1.csv hotels-and-stations-1.csv missing-locations.csv)

    assert files["bookmarks-1.csv"] =~ "\"Coffee, \"\"small\"\" & good\""
    assert files["bookmarks-1.csv"] =~ "Mo–Fr 08:00–18:00\nTry the cake."
    assert files["activities-1.csv"] =~ "清水寺"
    assert files["activities-1.csv"] =~ "\"Day 2\",\"2\",\"1\",\"2027-05-02\""
    assert files["missing-locations.csv"] =~ "Decide later"
    assert files["README.txt"] =~ "Latitude and Longitude"
    refute files["hotels-and-stations-1.csv"] =~ "Home airport"
  end

  test "CSV preserves southern and western coordinates while neutralizing formula text" do
    trip = %{
      trip()
      | activities: [
          %Activity{
            id: 1,
            day_index: 0,
            rank: 1,
            name: "=HYPERLINK(1)",
            location: point(-33.9, -70.6)
          }
        ]
    }

    {:ok, file} = Planning.export_map(trip, "google-maps")
    csv = files(file)["activities-1.csv"]
    assert csv =~ "\"'=HYPERLINK(1)\",\"-33.9\",\"-70.6\""
  end

  test "large Google layers are split at the provider's 2,000 row limit" do
    activity = hd(trip().activities)

    trip = %{
      trip()
      | activities: for(n <- 1..2001, do: %{activity | id: n, name: "Stop #{n}", rank: n})
    }

    {:ok, file} = Planning.export_map(trip, "google-maps")
    files = files(file)
    assert files["activities-2.csv"] =~ "Stop 2001"
    refute files["activities-1.csv"] =~ "Stop 2001"
  end

  test "undated trips, XML controls and empty exports are handled" do
    trip = %{
      trip()
      | start_date: nil,
        dates_unknown: true,
        activities: [
          %Activity{id: 1, name: "A\0B", rank: 1, day_index: 0, location: point(0.0, 0.0)}
        ]
    }

    {:ok, file} = Planning.export_map(trip, "organic-maps")
    xml = files(file)["doc.kml"]
    assert xpath(xml, ~x"//Placemark[1]/name/text()"s) == "D01 · 01 · AB"
    assert xpath(xml, ~x"//Placemark[1]/Point/coordinates/text()"s) == "0.0,0.0,0"
    empty = %{trip | activities: [], accommodations: [], bookmarked_places: [], transfers: []}
    assert {:error, :no_coordinates} = Planning.export_map(empty, "organic-maps")
    assert {:error, :unknown_format} = Planning.export_map(empty, "apple")
  end
end
