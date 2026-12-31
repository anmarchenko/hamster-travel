defmodule HamsterTravelWeb.AtlasLive.Discovery do
  @moduledoc "Illustrated maps and curated landmark spreads in the country reader."
  use HamsterTravelWeb, :html

  path = Path.expand("../../../../priv/atlas/discovery.json", __DIR__)
  @external_resource path
  @places path |> File.read!() |> Jason.decode!()

  plates = Path.expand("../../../../priv/atlas/plates.json", __DIR__)
  @external_resource plates
  @plates plates |> File.read!() |> Jason.decode!()

  notes = Path.expand("../../../../priv/atlas/sights.json", __DIR__)
  @external_resource notes
  @notes notes |> File.read!() |> Jason.decode!()

  landmarks = Path.expand("../../../../priv/atlas/landmarks.json", __DIR__)
  @external_resource landmarks
  @landmarks landmarks |> File.read!() |> Jason.decode!()

  @spec pages(String.t()) :: [String.t()]
  def pages(iso) do
    map = if Map.has_key?(@places, iso), do: ["discovery"], else: []
    map ++ Enum.map(landmark_spreads(iso), &elem(&1, 0))
  end

  defp landmark_spreads(iso) do
    @landmarks
    |> Map.get(iso, [])
    |> Enum.chunk_every(2)
    |> Enum.with_index(fn entries, index -> {"landmarks-#{index + 1}", entries} end)
  end

  attr :book, :map, required: true
  attr :page, :string, required: true

  def landmarks(assigns) do
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    {_, entries} = List.keyfind(landmark_spreads(assigns.book.country.iso), assigns.page, 0)

    sights =
      Enum.map(entries, fn entry ->
        guide = with_guide(entry, locale)
        copy = entry[locale] || entry["en"]

        %{
          title: copy["title"],
          location: copy["location"],
          art: art_path(entry),
          note: guide["note"],
          source: guide["source"],
          maps:
            "https://www.google.com/maps/search/?" <>
              URI.encode_query(api: 1, query: entry["query"])
        }
      end)

    assigns = assign(assigns, sights: sights, single: length(sights) == 1)

    ~H"""
    <h1 class="sr-only">{@book.title} · {gettext("Landmarks")}</h1>
    <section :for={sight <- @sights} class={["atlas-landmark", @single && "landmark-solo"]}>
      <a
        href={sight.maps}
        target="_blank"
        rel="noopener noreferrer"
        aria-label={sight.title <> " · Google Maps"}
        class="landmark-art"
      >
        <img src={sight.art} width="360" height="252" alt="" />
      </a>
      <div class="landmark-copy">
        <p class="landmark-location">{sight.location}</p>
        <h2>{sight.title}</h2>
        <p class="landmark-note">{sight.note}</p>
        <footer>
          <a href={sight.maps} target="_blank" rel="noopener noreferrer">
            <.icon name="hero-map-pin" class="size-4" /> Google Maps
          </a>
          <.credit href={sight.source}>{gettext("Visitor guide")}</.credit>
        </footer>
      </div>
    </section>
    """
  end

  attr :book, :map, required: true

  def spread(assigns) do
    iso = assigns.book.country.iso
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    places = Enum.map(Map.fetch!(@places, iso), &Map.put(&1, "name", &1[locale] || &1["en"]))

    kinds = Enum.map(places, & &1["kind"])
    {sights, places} = Enum.split_with(places, & &1["art"])
    lines = title_lines(iso, assigns.book.title)

    assigns =
      assign(assigns,
        sights: Enum.map(sights, &with_guide(&1, locale)),
        file: String.downcase(iso),
        places: places,
        labels: labels(iso),
        unit_map: Map.has_key?(@plates, iso),
        title_y: Map.get(%{"JP" => 207, "AT" => 207, "IS" => 70, "BQ" => 58}, iso, 90),
        title_lines: lines,
        title_size: if(length(lines) > 1, do: 30, else: 47),
        kinds: kinds,
        scales: [Map.put(scale(iso), :y, 600) | inset_scales(iso)]
      )

    ~H"""
    <section id="atlas-discovery" phx-hook="DiscoveryMap">
      <h1 class="sr-only">{@book.title} · {gettext("Discovery")}</h1>
      <svg
        class="discovery-plate"
        viewBox="0 0 920 640"
        data-center-x={if @file == "jp", do: 530, else: 460}
        role="group"
        aria-label={gettext("Map of %{country}", country: @book.title)}
      >
        <image href={~p"/images/atlas/discovery/#{@file <> ".webp"}"} width="920" height="640" />
        <image href={~p"/images/atlas/discovery/#{@file <> ".svg"}"} width="920" height="640" />
        <g fill="none" stroke="#634c32" opacity=".58">
          <rect x="11" y="11" width="898" height="618" stroke-width="1.5" />
          <rect x="15" y="15" width="890" height="610" stroke-width=".6" />
        </g>
        <g transform={"translate(162 #{@title_y})"} fill="#243f42">
          <text
            :for={{line, index} <- Enum.with_index(@title_lines, 1 - length(@title_lines))}
            y={index * 36}
            class="plate-title"
            style={"font-size: #{min(@title_size, div(415, String.length(line)))}px"}
            text-anchor="middle"
          >
            {line}
          </text>
          <path d="M-78 16H-12M12 16H78" stroke="currentColor" />
          <path d="M-9 16L0 12 9 16 0 20Z" fill="#9d492e" />
        </g>
        <.compass />
        <g
          :for={scale <- @scales}
          transform={"translate(#{scale.x} #{scale.y})"}
          fill="#344b4e"
        >
          <text y="-7" font-size="14">0</text>
          <text x={scale.width} y="-7" font-size="14" text-anchor="end">
            {gettext("%{distance} km", distance: scale.km)}
          </text>
          <rect width={scale.width} height="4" fill="#fff5da" stroke="#344b4e" />
          <rect width={scale.width / 2} height="4" />
        </g>
        <text
          :for={{text, x, y, angle, kind} <- @labels}
          class={"plate-#{kind}"}
          text-anchor="middle"
          transform={"translate(#{x} #{y}) rotate(#{angle})"}
        >
          {text}
        </text>
        <a
          :for={point <- @sights}
          class={"plate-point plate-highlight plate-#{point["kind"]}"}
          data-sight={point["art"]}
          target="_blank"
          rel="noopener noreferrer"
          href={maps_url(point)}
          aria-haspopup="dialog"
          aria-label={point["name"]}
        >
          <g class="sight-pin" aria-hidden="true">
            <line x1={point["x"]} y1={point["y"]} x2={point["tx"]} y2={point["ty"] - 40} />
            <g transform={"translate(#{point["x"]} #{point["y"]})"}>
              <.symbol kind={point["kind"]} radius={point["radius"]} />
            </g>
          </g>
          <image
            x={point["tx"] - 57}
            y={point["ty"] - 99}
            width="114"
            height="80"
            href={art_path(point)}
          />
          <text x={point["tx"]} y={point["ty"]} text-anchor="middle">{point["name"]}</text>
        </a>
        <a
          :for={point <- @places}
          class={"plate-point plate-#{point["kind"]}"}
          target="_blank"
          rel="noopener noreferrer"
          href={maps_url(point)}
          aria-label={point["name"]}
        >
          <title>{point["name"]} · Google Maps</title>
          <line x1={point["x"]} y1={point["y"]} x2={point["tx"]} y2={point["ty"] - 5} />
          <g transform={"translate(#{point["x"]} #{point["y"]})"}>
            <.symbol kind={point["kind"]} radius={point["radius"]} />
          </g>
          <text
            x={point["tx"]}
            y={point["ty"]}
            text-anchor={point["align"]}
            dx={offset(point["align"])}
          >
            {point["name"]}
          </text>
        </a>
      </svg>
      <div class="discovery-key">
        <span
          :for={
            {kind, title} <- [
              {"sight", gettext("Landmark")},
              {"capital",
               if(@file == "ps", do: gettext("Administrative center"), else: gettext("Capital"))},
              {"city", gettext("City")},
              {"park", gettext("National park")},
              {"peak", gettext("Peak")}
            ]
          }
          :if={kind in @kinds}
        >
          <svg width="20" height="20" viewBox="-10 -10 20 20" aria-hidden="true"><.symbol
            kind={kind}
            radius={4}
          /></svg>
          {title}
        </span>
        <button type="button" class="open-plate" aria-haspopup="dialog">
          <.icon name="hero-arrows-pointing-out" class="size-5" />
          {gettext("Enlarge map")}
        </button>
      </div>
      <div class="discovery-index">
        <h2>{gettext("Highlights")}</h2>
        <a
          :for={point <- @sights}
          data-sight={point["art"]}
          aria-haspopup="dialog"
          href={maps_url(point)}
          target="_blank"
          rel="noopener noreferrer"
        >
          <img width="90" height="63" src={art_path(point)} alt="" />
          {point["name"]}
        </a>
        <h2>{gettext("Places on the map")}</h2>
        <a :for={point <- @places} href={maps_url(point)} target="_blank" rel="noopener noreferrer">
          <svg width="20" height="20" viewBox="-10 -10 20 20" aria-hidden="true">
            <.symbol kind={point["kind"]} radius={4} />
          </svg>
          {point["name"]}
        </a>
      </div>
      <details class="discovery-sources">
        <summary>{gettext("Map sources")}</summary>
        <p>
          <span :if={@file in ~w(ad ag ai as aw bl bm bq fo gg gi gu im je ms ky pm)}>
            <.credit href="https://www.geoboundaries.org/">geoBoundaries</.credit>
            (<.credit href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</.credit>) ·
          </span>
          <span :if={@file in ~w(ax bh gd li mc sm)}>
            <.credit href="https://www.geoboundaries.org/">geoBoundaries · Wambacher</.credit>
            ·
          </span>
          <span :if={@file in ~w(va mt lc)}>
            <.credit href="https://www.geoboundaries.org/">geoBoundaries · Wikimedia Commons</.credit>
            ·
          </span>
          <span :if={@file == "bb"}>
            <.credit href="https://www.geoboundaries.org/">geoBoundaries</.credit>
            · {gettext("Outline adapted from")}
            <.credit href="https://commons.wikimedia.org/wiki/File:Barbados_parishes_blank.png">
              Golbez · Wikimedia Commons
            </.credit>
            (<.credit href="https://creativecommons.org/licenses/by/2.5/">CC BY 2.5</.credit>) ·
          </span>
          <span :if={@file in ~w(mf sx)}>
            <.credit href="https://geo.api.gouv.fr/decoupage-administratif/communes">
              IGN · API Découpage administratif
            </.credit>
            ·
          </span>
          <span :if={@file in ~w(ck cx dj dm fm gf gn io ki kn th tk vc ve vg vi wf)}>
            <.credit href="https://www.soest.hawaii.edu/pwessel/gshhg/">GSHHG</.credit>
            ·
          </span>
          <span :if={
            @unit_map or
              @file in ~w(ae ai ar au aw ax az ba bb bd be bf bg bh bi bj bm bn bo bq br bs)
          }>
            <.credit href="https://www.openstreetmap.org/copyright">
              © OpenStreetMap contributors
            </.credit>
            ·
          </span>
          <.credit href="https://www.naturalearthdata.com/">Natural Earth</.credit>
          ·
          <.credit href="https://www.geonames.org/">GeoNames</.credit>
          (<.credit href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</.credit>) ·
          <.credit href="https://zenodo.org/records/7254221">
            © ESA WorldCover consortium 2021
          </.credit>
          (<.credit href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</.credit>)
        </p>
        <p>
          {gettext(
            "Tree symbols show areas of tree cover. Park markers show selected locations within national parks."
          )}
        </p>
        <p>
          <.credit href="https://github.com/tilezen/joerd/blob/master/docs/attribution.md">
            Mapzen Terrain Tiles
          </.credit>
          <span :if={@file in ~w(au cc cx nf)}> · © Commonwealth of Australia (Geoscience Australia) 2017</span>
          · GMTED2010, SRTM © U.S. Geological Survey · ETOPO1, NOAA · EU-DEM, Copernicus data and information funded by the European Union · © offene Daten Österreichs, Digitales Geländemodell Österreich · ArcticDEM, DigitalGlobe imagery, NSF awards 1043681, 1559691, 1542736
        </p>
      </details>
      <dialog class="map-zoom" aria-label={gettext("Map of %{country}", country: @book.title)}>
        <div class="zoom-tools">
          <button type="button" data-zoom="out" aria-label={gettext("Zoom out")}><.icon
            name="hero-minus"
            class="size-5"
          /></button>
          <button type="button" data-zoom="in" aria-label={gettext("Zoom in")}><.icon
            name="hero-plus"
            class="size-5"
          /></button>
          <button type="button" data-close aria-label={gettext("Close map")}><.icon
            name="hero-x-mark"
            class="size-5"
          /></button>
        </div>
        <div class="zoom-scroll" tabindex="0"></div>
      </dialog>
      <dialog
        :for={point <- @sights}
        class="sight-guide"
        id={"sight-#{point["art"]}"}
        aria-label={point["name"]}
      >
        <form method="dialog">
          <button aria-label={gettext("Close")}><.icon name="hero-x-mark" class="size-5" /></button>
        </form>
        <img src={art_path(point)} width="210" height="147" alt="" />
        <h2>{point["name"]}</h2>
        <p>{point["note"]}</p>
        <footer>
          <.credit href={maps_url(point)}>Google Maps</.credit>
          <.credit href={point["source"]}>{gettext("Visitor guide")}</.credit>
        </footer>
      </dialog>
    </section>
    """
  end

  defp with_guide(point, locale) do
    guide = Map.fetch!(@notes, point["art"])
    Map.merge(point, %{"note" => guide[locale] || guide["en"], "source" => guide["source"]})
  end

  defp art_path(point), do: ~p"/images/atlas/discovery/sights/#{point["art"] <> ".svg"}"

  defp offset("start"), do: 4
  defp offset("end"), do: -4
  defp offset(_), do: 0

  defp maps_url(point),
    do: "https://www.google.com/maps/search/?api=1&query=#{point["lat"]},#{point["lon"]}"

  defp title_lines("BQ", _title), do: [gettext("Caribbean Netherlands")]

  defp title_lines(iso, title) when iso in ~w(AE AG AS AX BA BF) do
    case String.split(title, " ") do
      [one, two, last] -> [one <> " " <> two, last]
      words -> words
    end
  end

  defp title_lines(_iso, title) do
    if String.length(title) > 15 do
      words = String.split(title)

      {left, right} =
        1..length(words)
        |> Enum.map(&Enum.split(words, &1))
        |> Enum.map(fn {a, b} -> {Enum.join(a, " "), Enum.join(b, " ")} end)
        |> Enum.min_by(fn {a, b} -> abs(String.length(a) - String.length(b)) end)

      Enum.reject([left, right], &(&1 == ""))
    else
      [title]
    end
  end

  defp inset_scales("AS"), do: [%{x: 598, y: 585, km: 10, width: 83}]

  defp inset_scales("BQ") do
    for y <- [340, 582], do: %{x: 576, y: y, km: 2, width: 2 / 0.042}
  end

  defp inset_scales("CK"), do: [%{x: 640, y: 409, km: 5, width: 5 / 0.079}]
  defp inset_scales("CL"), do: [%{x: 79, y: 292, km: 10, width: 10 / 0.19}]
  defp inset_scales("EC"), do: [%{x: 59, y: 376, km: 100, width: 100 / 1.65}]

  defp inset_scales("US") do
    [
      %{x: 35, y: 443, km: 1500, width: 1500 / 19.5},
      %{x: 745, y: 593, km: 300, width: 300 / 4.65}
    ]
  end

  defp inset_scales(_iso), do: []

  defp scale("JP"), do: %{x: 41, km: 300, width: 300 / 3.17}
  defp scale("AT"), do: %{x: 41, km: 100, width: 100 / 0.735}
  defp scale("IS"), do: %{x: 747, km: 100, width: 100 / 0.775}
  defp scale("AD"), do: %{x: 41, km: 5, width: 5 / 0.052}
  defp scale("AE"), do: %{x: 41, km: 100, width: 100 / 0.76}
  defp scale("AF"), do: %{x: 41, km: 200, width: 200 / 1.99}
  defp scale("AG"), do: %{x: 734, km: 20, width: 20 / 0.176}
  defp scale("AI"), do: %{x: 41, km: 5, width: 5 / 0.042}
  defp scale("AL"), do: %{x: 734, km: 100, width: 100 / 0.635}
  defp scale("AM"), do: %{x: 41, km: 50, width: 50 / 0.53}
  defp scale("AO"), do: %{x: 41, km: 300, width: 300 / 2.92}
  defp scale("AR"), do: %{x: 41, km: 600, width: 600 / 6.72}
  defp scale("AS"), do: %{x: 41, km: 5, width: 5 / 0.058}

  defp scale("AU"), do: %{x: 41, km: 700, width: 700 / 7.08}
  defp scale("AW"), do: %{x: 41, km: 5, width: 5 / 0.046}
  defp scale("AX"), do: %{x: 41, km: 15, width: 15 / 0.145}
  defp scale("AZ"), do: %{x: 41, km: 100, width: 100 / 0.77}
  defp scale("BA"), do: %{x: 41, km: 60, width: 60 / 0.59}
  defp scale("BB"), do: %{x: 41, km: 5, width: 5 / 0.065}
  defp scale("BD"), do: %{x: 41, km: 120, width: 120 / 1.24}
  defp scale("BE"), do: %{x: 41, km: 50, width: 50 / 0.448}
  defp scale("BF"), do: %{x: 41, km: 150, width: 150 / 1.3}
  defp scale("BG"), do: %{x: 41, km: 100, width: 100 / 0.86}

  defp scale("BH"), do: %{x: 41, km: 15, width: 15 / 0.163}
  defp scale("BI"), do: %{x: 41, km: 50, width: 50 / 0.475}
  defp scale("BJ"), do: %{x: 41, km: 150, width: 150 / 1.33}
  defp scale("BL"), do: %{x: 41, km: 1, width: 1 / 0.014}
  defp scale("BM"), do: %{x: 41, km: 4, width: 4 / 0.036}
  defp scale("BN"), do: %{x: 41, km: 25, width: 25 / 0.239}
  defp scale("BO"), do: %{x: 41, km: 300, width: 300 / 2.92}
  defp scale("BQ"), do: %{x: 41, km: 7, width: 7 / 0.066}
  defp scale("BR"), do: %{x: 41, km: 900, width: 900 / 8.53}
  defp scale("BS"), do: %{x: 41, km: 150, width: 150 / 1.295}

  defp scale(iso) do
    plate = Map.fetch!(@plates, iso)
    %{x: 41, km: plate["km"], width: plate["width"]}
  end

  defp labels("JP") do
    [
      {gettext("Sea of Japan"), 169, 280, -15, "sea"},
      {gettext("Pacific Ocean"), 756, 243, -18, "sea"},
      {gettext("Hokkaido"), 582, 71, 0, "region"},
      {gettext("Honshu"), 530, 267, -73, "region"},
      {gettext("Shikoku"), 341, 477, -19, "region"},
      {gettext("Ryukyu Islands"), 737, 490, 0, "region"}
    ]
  end

  defp labels("AT") do
    [
      {gettext("Danube"), 617, 245, -9, "river"},
      {gettext("Inn"), 303, 342, -36, "river"},
      {gettext("Mur"), 660, 372, 33, "river"},
      {gettext("Eastern Alps"), 511, 416, -12, "region"},
      {gettext("Germany"), 434, 82, 0, "neighbor"},
      {gettext("Czechia"), 705, 57, 0, "neighbor"},
      {gettext("Hungary"), 840, 410, 0, "neighbor"},
      {gettext("Slovenia"), 665, 565, 0, "neighbor"},
      {gettext("Italy"), 189, 554, 0, "neighbor"}
    ]
  end

  defp labels("IS") do
    [
      {gettext("Greenland Sea"), 431, 67, 0, "sea"},
      {gettext("North Atlantic Ocean"), 713, 553, -8, "sea"},
      {gettext("Westfjords"), 244, 202, -18, "region"},
      {gettext("Highlands"), 519, 301, 0, "region"},
      {gettext("Vatnajökull"), 600, 393, -10, "ice"},
      {gettext("Þjórsá"), 421, 429, -44, "river"}
    ]
  end

  defp labels("AD") do
    [
      {gettext("France"), 628, 58, 0, "neighbor"},
      {gettext("Spain"), 469, 595, 0, "neighbor"},
      {gettext("Pyrenees"), 418, 161, -14, "region"}
    ]
  end

  defp labels("AE") do
    [
      {gettext("Persian Gulf"), 245, 153, -10, "sea"},
      {gettext("Oman"), 756, 478, 0, "neighbor"},
      {gettext("Saudi Arabia"), 233, 571, 0, "neighbor"},
      {gettext("Liwa Oasis"), 417, 525, 8, "region"}
    ]
  end

  defp labels("AF") do
    [
      {gettext("Hindu Kush"), 583, 211, -24, "region"},
      {gettext("Pakistan"), 621, 462, 0, "neighbor"},
      {gettext("Iran"), 79, 393, 0, "neighbor"},
      {gettext("Helmand"), 261, 525, -45, "river"}
    ]
  end

  defp labels("AG") do
    [
      {gettext("Caribbean Sea"), 186, 298, -10, "sea"},
      {gettext("Atlantic Ocean"), 729, 233, 10, "sea"},
      {gettext("Antigua"), 517, 410, 0, "region"},
      {gettext("Barbuda"), 512, 217, 0, "region"},
      {gettext("Redonda"), 161, 594, 0, "region"}
    ]
  end

  defp labels("AI") do
    [
      {gettext("Caribbean Sea"), 615, 484, -16, "sea"},
      {gettext("Atlantic Ocean"), 256, 230, -14, "sea"},
      {gettext("Scrub Island"), 721, 180, 0, "region"}
    ]
  end

  defp labels("AL") do
    [
      {gettext("Adriatic Sea"), 190, 213, -15, "sea"},
      {gettext("North Macedonia"), 711, 302, 0, "neighbor"},
      {gettext("Greece"), 658, 592, 0, "neighbor"},
      {gettext("Montenegro"), 301, 127, 0, "neighbor"}
    ]
  end

  defp labels("AM") do
    [
      {gettext("Georgia"), 365, 51, 0, "neighbor"},
      {gettext("Lake Sevan"), 536, 306, 39, "river"},
      {gettext("Türkiye"), 113, 367, 0, "neighbor"},
      {gettext("Iran"), 740, 603, 0, "neighbor"},
      {gettext("Azerbaijan"), 724, 344, 0, "neighbor"}
    ]
  end

  defp labels("AO") do
    [
      {gettext("South Atlantic Ocean"), 91, 283, -74, "sea"},
      {gettext("Namibia"), 472, 594, 0, "neighbor"},
      {gettext("Zambia"), 748, 462, 0, "neighbor"},
      {gettext("Cuanza"), 438, 339, 65, "river"}
    ]
  end

  defp labels("AR") do
    [
      {gettext("Andes"), 391, 146, -79, "region"},
      {gettext("Patagonia"), 410, 436, -80, "region"},
      {gettext("South Atlantic Ocean"), 710, 552, -12, "sea"},
      {gettext("Chile"), 352, 310, -78, "neighbor"}
    ]
  end

  defp labels("AS") do
    [
      {gettext("South Pacific Ocean"), 206, 202, -15, "sea"},
      {gettext("Tutuila"), 357, 335, -14, "region"},
      {gettext("Manuʻa Islands"), 792, 481, 0, "region"}
    ]
  end

  defp labels("AU") do
    [
      {gettext("Indian Ocean"), 151, 507, -12, "sea"},
      {gettext("Coral Sea"), 698, 114, 19, "sea"},
      {gettext("Great Victoria Desert"), 336, 373, 2, "region"}
    ]
  end

  defp labels("AW") do
    [
      {gettext("Caribbean Sea"), 257, 484, 13, "sea"},
      {gettext("Arikok"), 539, 400, 28, "region"}
    ]
  end

  defp labels("AX") do
    [
      {gettext("Sea of Åland"), 154, 466, -13, "sea"},
      {gettext("Archipelago Sea"), 589, 565, -10, "sea"},
      {gettext("Fasta Åland"), 368, 235, -6, "region"}
    ]
  end

  defp labels("AZ") do
    [
      {gettext("Caspian Sea"), 731, 536, -16, "sea"},
      {gettext("Greater Caucasus"), 458, 103, 26, "region"},
      {gettext("Iran"), 398, 534, 0, "neighbor"},
      {gettext("Kura"), 475, 314, 28, "river"}
    ]
  end

  defp labels("BA") do
    [
      {gettext("Croatia"), 421, 66, 0, "neighbor"},
      {gettext("Serbia"), 792, 214, 0, "neighbor"},
      {gettext("Montenegro"), 691, 531, 0, "neighbor"},
      {gettext("Dinaric Alps"), 322, 267, 30, "region"}
    ]
  end

  defp labels("BB") do
    [
      {gettext("Atlantic Ocean"), 686, 173, 17, "sea"},
      {gettext("Caribbean Sea"), 154, 393, -8, "sea"}
    ]
  end

  defp labels("BD") do
    [
      {gettext("India"), 125, 510, 0, "neighbor"},
      {gettext("Bay of Bengal"), 489, 577, -13, "sea"},
      {gettext("Jamuna"), 404, 243, 71, "river"}
    ]
  end

  defp labels("BE") do
    [
      {gettext("France"), 279, 470, 0, "neighbor"},
      {gettext("Netherlands"), 736, 176, 0, "neighbor"},
      {gettext("Germany"), 827, 394, 0, "neighbor"},
      {gettext("Ardennes"), 622, 452, 28, "region"}
    ]
  end

  defp labels("BF") do
    [
      {gettext("Mali"), 178, 182, 0, "neighbor"},
      {gettext("Niger"), 736, 238, 0, "neighbor"},
      {gettext("Ghana"), 473, 589, 0, "neighbor"},
      {gettext("Sahel"), 508, 142, -8, "region"}
    ]
  end

  defp labels("BG") do
    [
      {gettext("Romania"), 578, 86, 0, "neighbor"},
      {gettext("Greece"), 592, 562, 0, "neighbor"},
      {gettext("Black Sea"), 814, 447, -21, "sea"},
      {gettext("Balkan Mountains"), 442, 244, -3, "region"}
    ]
  end

  defp labels("BH") do
    [
      {gettext("Persian Gulf"), 634, 452, -12, "sea"},
      {gettext("Hawar Islands"), 440, 552, 11, "region"}
    ]
  end

  defp labels("BI") do
    [
      {gettext("Ruvubu"), 520, 150, -40, "region"}
    ]
  end

  defp labels("BJ") do
    [
      {gettext("Gulf of Guinea"), 350, 610, 0, "sea"},
      {gettext("Atakora"), 431, 227, -48, "region"}
    ]
  end

  defp labels("BL") do
    [
      {gettext("Atlantic Ocean"), 610, 154, 12, "sea"},
      {gettext("Caribbean Sea"), 349, 565, 12, "sea"}
    ]
  end

  defp labels("BM") do
    [
      {gettext("North Atlantic Ocean"), 684, 492, -20, "sea"},
      {gettext("Great Sound"), 337, 324, -12, "sea"}
    ]
  end

  defp labels("BN") do
    [
      {gettext("South China Sea"), 187, 225, -5, "sea"},
      {gettext("Borneo"), 386, 514, 12, "region"}
    ]
  end

  defp labels("BO") do
    [
      {gettext("Altiplano"), 327, 521, 73, "region"},
      {gettext("Gran Chaco"), 500, 459, 3, "region"}
    ]
  end

  defp labels("BQ") do
    [
      {gettext("Caribbean Sea"), 170, 265, 8, "sea"},
      {gettext("Bonaire"), 370, 302, 13, "region"},
      {gettext("Saba"), 624, 187, 0, "region"},
      {gettext("Sint Eustatius"), 680, 407, 0, "region"}
    ]
  end

  defp labels("BR") do
    [
      {gettext("Amazon Basin"), 353, 111, 4, "region"}
    ]
  end

  defp labels("BS") do
    [
      {gettext("Atlantic Ocean"), 736, 487, -15, "sea"},
      {gettext("Great Bahama Bank"), 301, 496, 19, "sea"}
    ]
  end

  defp labels(iso) do
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    for [en, ru, x, y, angle, kind] <- Map.fetch!(@plates, iso)["labels"] do
      {if(locale == "ru", do: ru, else: en), x, y, angle, kind}
    end
  end

  defp symbol(assigns) do
    ~H"""
    <g stroke="#fff4d8" stroke-width="1.6">
      <%= case @kind do %>
        <% "capital" -> %>
          <path d="M0 -10L2.5 -3 10 -3 4 1 6 9 0 4 -6 9 -4 1 -10 -3 -2.5 -3Z" fill="#a43123" />
        <% "park" -> %>
          <circle r="9" fill="#155538" />
          <path d="M0 -6L-5 4H5Z" fill="#fff6d8" stroke="none" />
          <path d="M0 3V6" />
        <% "peak" -> %>
          <path d="M-8 5L0 -9 8 5Z" fill="#99442c" />
        <% "sight" -> %>
          <circle r="4.5" fill="#a43123" />
        <% _ -> %>
          <circle r={@radius} fill="#332920" />
      <% end %>
    </g>
    """
  end

  defp compass(assigns) do
    ~H"""
    <g
      transform="translate(833 91)"
      fill="#785337"
      stroke="#765638"
      stroke-width=".9"
      aria-hidden="true"
    >
      <circle r="29" fill="none" />
      <circle r="25" fill="none" />
      <path
        :for={i <- 0..7}
        transform={"rotate(#{i*45})"}
        d={if rem(i, 2) == 0, do: "M0 -40L7 0H-7Z", else: "M0 -26L4 0H-4Z"}
        fill="#fff0cb"
      />
      <path
        :for={i <- 0..7}
        transform={"rotate(#{i*45})"}
        d={if rem(i, 2) == 0, do: "M0 -40L7 0H0Z", else: "M0 -26L4 0H0Z"}
      />
      <circle r="4" fill="#f3cb7c" />
      <text y="-44" text-anchor="middle" stroke="none" font-size="15">N</text>
    </g>
    """
  end

  attr :href, :string, required: true
  slot :inner_block, required: true

  defp credit(assigns) do
    ~H"""
    <a target="_blank" rel="noopener noreferrer" href={@href}>{render_slot(@inner_block)}</a>
    """
  end
end
