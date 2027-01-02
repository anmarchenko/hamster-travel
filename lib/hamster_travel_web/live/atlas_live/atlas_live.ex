defmodule HamsterTravelWeb.AtlasLive do
  @moduledoc "The world atlas library and country guides."
  use HamsterTravelWeb, :live_view

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravelWeb.AtlasLive.{Cover, Discovery, Journals, Reader, Soul}

  @featured_count 8

  @impl true
  def mount(_params, _session, socket) do
    continents = [
      {"AF", gettext("Africa")},
      {"AN", gettext("Antarctica")},
      {"AS", gettext("Asia")},
      {"EU", gettext("Europe")},
      {"NA", gettext("North America")},
      {"OC", gettext("Oceania")},
      {"SA", gettext("South America")}
    ]

    labels = Map.new(continents)

    books =
      Geo.list_countries()
      |> Enum.map(&book(&1, labels))
      |> Enum.sort_by(& &1.title)

    {:ok,
     assign(socket,
       active_nav: atlas_nav_item(),
       continents: continents,
       books: books
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    q = text_param(params["q"])
    continent = text_param(params["continent"])
    filters = query_params(q: q, continent: continent)
    books = filter_books(socket.assigns.books, q, continent)

    socket =
      assign(socket, filters: filters, q: q, continent: continent, requested_page: params["page"])

    case socket.assigns.live_action do
      :index -> library(socket, books)
      :show -> guide(socket, books, String.upcase(params["iso"]), params["shelf"])
    end
  end

  @impl true
  def handle_event("filter", %{"q" => q, "continent" => continent}, socket) do
    filters = query_params(q: text_param(q), continent: text_param(continent))
    {:noreply, push_patch(socket, to: ~p"/atlas?#{filters}", replace: true)}
  end

  defp library(socket, books) do
    socket = assign(socket, page_title: gettext("World atlas"), results: books)

    if socket.assigns.filters == [] do
      {:noreply,
       socket
       |> assign_new(:featured, fn -> featured_books(books, socket.assigns.current_user) end)
       |> assign_new(:shelves, fn -> Enum.chunk_by(books, & &1.country.continent) end)}
    else
      {:noreply, socket}
    end
  end

  defp featured_books(books, user) do
    today = Date.utc_today()

    destinations = Planning.destination_country_codes(user, today)

    # Keep the daily shuffle stable across LiveView mounts and return visits.
    books
    |> Enum.sort_by(fn %{country: %{iso: iso}} ->
      {priority(destinations[iso]), :erlang.phash2({user.id, today, iso})}
    end)
    |> Enum.take(@featured_count)
  end

  defp priority(:planned), do: 0
  defp priority(:draft), do: 1
  defp priority(nil), do: 2

  defp guide(%{assigns: %{filters: []}} = socket, books, iso, "featured") do
    featured = featured_books(books, socket.assigns.current_user)

    if Enum.any?(featured, &(&1.country.iso == iso)) do
      open_book(
        assign(socket, filters: [shelf: "featured"]),
        featured,
        iso,
        ~p"/atlas#featured-#{iso}"
      )
    else
      guide(socket, books, iso, nil)
    end
  end

  defp guide(socket, books, iso, _shelf) do
    open_book(socket, books, iso, ~p"/atlas?#{socket.assigns.filters}" <> "#book-#{iso}")
  end

  defp open_book(socket, books, iso, back) do
    case Enum.find_index(books, &(&1.country.iso == iso)) do
      nil ->
        {:noreply, push_navigate(socket, to: ~p"/atlas", replace: true)}

      index ->
        book = Enum.at(books, index)
        countries = Enum.map(socket.assigns.books, & &1.country)
        instant = DateTime.utc_now()
        profile = Geo.country_profile(book.country, instant)
        home = socket.assigns.current_user.home_city
        differences = Geo.time_differences(profile, home, instant)

        essentials = Geo.travel_essentials(iso)

        journals = Journals.spreads(socket.assigns.current_user, iso)
        pages = guide_pages(iso, essentials) ++ Enum.map(journals, &elem(&1, 0))

        requested = socket.assigns.requested_page
        page = if requested in pages, do: requested, else: "overview"

        {:noreply,
         assign(socket,
           pages: pages,
           page: page,
           volumes: Journals.volumes(socket.assigns.current_user, journals, page),
           essentials: essentials,
           page_title: book.title,
           book: book,
           back: back,
           next: if(length(books) > 1, do: Enum.at(books, index + 1, hd(books))),
           capital_rows: capital_rows(iso, Geo.capital_names(book.country)),
           profile: profile,
           time_difference: time_difference(differences, Geo.city_name(home)),
           region: region_name(iso) || book.continent,
           density: Geo.population_density(book.country),
           gdp: Geo.gdp_per_capita(book.country),
           currency: currency(book.country),
           rankings: Geo.country_rankings(book.country, countries),
           continent_rankings: Geo.continent_rankings(book.country, countries),
           languages:
             profile.official_languages |> Enum.map(&language_name/1) |> Enum.reject(&is_nil/1)
         )}
    end
  end

  defp guide_pages(iso, essentials) do
    practical_pages = if essentials.climate, do: ~w(planning arrival), else: ~w(arrival)
    ["overview"] ++ Soul.pages(iso) ++ Discovery.pages(iso) ++ practical_pages
  end

  defp capital_rows(_, []), do: []
  defp capital_rows("EH", names), do: [{gettext("Main city"), names}]
  defp capital_rows("GS", names), do: [{gettext("Administrative center"), names}]

  defp capital_rows("LK", [kotte, colombo]) do
    [{gettext("Administrative capital"), [kotte]}, {gettext("Commercial capital"), [colombo]}]
  end

  defp capital_rows("PS", [jerusalem, ramallah]) do
    [{gettext("Declared capital"), [jerusalem]}, {gettext("Administrative center"), [ramallah]}]
  end

  defp capital_rows(_, [name]), do: [{gettext("Capital"), [name]}]
  defp capital_rows(_, names), do: [{gettext("Capitals"), names}]

  defp google_maps_url(city, country) do
    place = [city, country] |> Enum.uniq() |> Enum.join(", ")
    "https://www.google.com/maps/search/?" <> URI.encode_query(api: 1, query: place)
  end

  attr :book, :map, required: true
  attr :mode, :atom, values: [:featured, :spine, :result], required: true
  attr :filters, :list, default: []

  defp country_book(assigns) do
    ~H"""
    <.atlas_link
      id={
        if @mode == :featured, do: "featured-#{@book.country.iso}", else: "book-#{@book.country.iso}"
      }
      country={@book.country.iso}
      filters={@filters}
      new_tab={false}
      class={["atlas-book", @mode == :spine && "atlas-upright"]}
      aria-label={@book.title}
      style={Cover.style(@book)}
    >
      <div :if={@mode == :spine} class="atlas-spine" aria-hidden="true">
        <.flag_image country={@book.country.iso} size={20} loading="lazy" />
        <span class={Cover.title_size(@book.title)}>{@book.title}</span>
        <small>{@book.country.iso}</small>
      </div>
      <div class="atlas-face">
        <div class="atlas-binding">
          <div class={["atlas-title", Cover.title_size(@book.title)]}>{@book.title}</div>
          <span class="atlas-continent">{@book.continent}</span>
          <img
            src={~p"/images/atlas/#{@book.cover <> ".svg"}"}
            alt=""
            loading={if @mode == :featured, do: "eager", else: "lazy"}
          />
        </div>
      </div>
    </.atlas_link>
    """
  end

  defp book(country, continents) do
    title =
      case Localize.Territory.display_name(country.iso) do
        {:ok, name} -> name
        _ -> Geo.country_name(country)
      end

    names = [title, country.name, country.name_ru] |> Enum.join(" ") |> String.downcase()

    %{
      title: title,
      country: country,
      names: names,
      continent: continents[country.continent],
      cover: Cover.scene(country.iso)
    }
  end

  defp filter_books(books, "", "") do
    Enum.sort_by(books, & &1.country.continent)
  end

  defp filter_books(books, q, continent) do
    term = String.downcase(q)
    code = String.upcase(q)

    Enum.filter(books, fn book ->
      (continent == "" or book.country.continent == continent) and
        (code in [book.country.iso, book.country.iso3] or String.contains?(book.names, term))
    end)
  end

  defp text_param(value) when is_binary(value), do: value |> String.trim() |> String.slice(0, 100)
  defp text_param(_value), do: ""

  defp region_name(iso) do
    with {:ok, [region | _]} <- Localize.Territory.parent(iso),
         {:ok, name} <- Localize.Territory.display_name(region) do
      name
    else
      _ -> nil
    end
  end

  defp time_zones([first, _, _ | _] = offsets) do
    last = List.last(offsets)

    if offsets == Enum.to_list(first..last//60) do
      gettext("%{first} to %{last}", first: utc_offset(first), last: utc_offset(last))
    else
      Enum.map_join(offsets, ", ", &utc_offset/1)
    end
  end

  defp time_zones(offsets), do: Enum.map_join(offsets, ", ", &utc_offset/1)

  defp time_difference([], _city), do: nil

  defp time_difference(offsets, city) do
    first = hd(offsets)
    last = List.last(offsets)

    interval =
      if first == last do
        signed_offset(first)
      else
        signed_offset(first) <> "…" <> signed_offset(last)
      end

    if rem(first, 60) == 0 and rem(last, 60) == 0 do
      gettext("%{city} %{offset} h", city: city, offset: interval)
    else
      gettext("%{city} %{offset}", city: city, offset: interval)
    end
  end

  defp utc_offset(0), do: "UTC"
  defp utc_offset(minutes), do: "UTC" <> signed_offset(minutes)

  defp signed_offset(0), do: "±0"

  defp signed_offset(minutes) do
    sign = if minutes < 0, do: "−", else: "+"
    hours = div(abs(minutes), 60)
    remainder = rem(abs(minutes), 60)

    suffix =
      if remainder == 0, do: "", else: ":" <> String.pad_leading(to_string(remainder), 2, "0")

    "#{sign}#{hours}#{suffix}"
  end

  defp gdp_source(:un),
    do: {gettext("UN Statistics"), "https://unstats.un.org/unsd/snaama/downloads"}

  defp gdp_source(:world_bank),
    do: {gettext("World Bank"), "https://data.worldbank.org/indicator/NY.GDP.PCAP.CD"}

  defp gdp_source(:imf),
    do: {gettext("IMF"), "https://www.imf.org/external/datamapper/NGDPDPC@WEO"}

  defp density_label(density) do
    places =
      cond do
        Decimal.lt?(density, 1) -> 3
        Decimal.lt?(density, 10) -> 1
        true -> 0
      end

    value = Formatter.Number.to_string!(Decimal.round(density, places))
    gettext("%{density} people/km²", density: value)
  end

  attr :world, :any, required: true
  attr :regional, :any, required: true
  attr :continent, :string, required: true

  defp ranking(assigns) do
    ~H"""
    <small :if={@world} class="atlas-ranking">
      <span>{gettext("%{rank} in the world", rank: ordinal(@world))}</span>
      <span :if={@regional}>{continent_rank(@continent, ordinal(@regional))}</span>
    </small>
    """
  end

  defp ordinal({position, _total}), do: Formatter.Number.to_string!(position, format: :ordinal)

  defp continent_rank("AF", rank), do: gettext("%{rank} in Africa", rank: rank)
  defp continent_rank("AN", rank), do: gettext("%{rank} in Antarctica", rank: rank)
  defp continent_rank("AS", rank), do: gettext("%{rank} in Asia", rank: rank)
  defp continent_rank("EU", rank), do: gettext("%{rank} in Europe", rank: rank)
  defp continent_rank("NA", rank), do: gettext("%{rank} in North America", rank: rank)
  defp continent_rank("OC", rank), do: gettext("%{rank} in Oceania", rank: rank)
  defp continent_rank("SA", rank), do: gettext("%{rank} in South America", rank: rank)

  # Language names missing from one or both supported locales in CLDR.
  defp language_name("bbo"), do: gettext("Bobo")
  defp language_name("ber"), do: gettext("Tamazight")
  defp language_name("bib"), do: gettext("Bissa")
  defp language_name("boz"), do: gettext("Bozo")
  defp language_name("cnr"), do: gettext("Montenegrin")
  defp language_name("dogon"), do: gettext("Dogon")
  defp language_name("hif"), do: gettext("Fiji Hindi")
  defp language_name("kao"), do: gettext("Kassonke")
  defp language_name("man"), do: gettext("Maninka")
  defp language_name("mey"), do: gettext("Hassaniya Arabic")
  defp language_name("myk"), do: gettext("Minyanka")
  defp language_name("nzs"), do: gettext("New Zealand Sign Language")
  defp language_name("senufo"), do: gettext("Senufo")
  defp language_name("sfs"), do: gettext("South African Sign Language")
  defp language_name("songhay"), do: gettext("Songhay")

  defp language_name(code) do
    case Localize.Language.display_name(code) do
      {:ok, name} -> name
      _ -> nil
    end
  end

  defp currency(%{currency_code: code, currency_name: name}) when code in [nil, ""], do: name

  defp currency(%{currency_code: code}) do
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    case Formatter.Currency.currency_for_code(code, locale: locale) do
      {:ok, currency} -> "#{currency.name} (#{code})"
      _ -> code
    end
  end
end
