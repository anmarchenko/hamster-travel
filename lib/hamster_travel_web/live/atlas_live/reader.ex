defmodule HamsterTravelWeb.AtlasLive.Reader do
  @moduledoc "Bookmarks and practical spreads in the country reader."
  use HamsterTravelWeb, :html

  alias HamsterTravel.Geo
  alias HamsterTravelWeb.AtlasLive.Plug

  attr :edge, :string, required: true
  attr :pages, :list, required: true
  attr :page, :string, required: true
  attr :iso, :string, required: true
  attr :filters, :list, required: true

  def controls(assigns) do
    index = Enum.find_index(assigns.pages, &(&1 == assigns.page))

    titles = %{
      overview: gettext("Overview"),
      soul: gettext("Soul"),
      discovery: gettext("Discovery"),
      essentials: gettext("Essentials"),
      journals: gettext("Travel journals")
    }

    sections =
      for page <- Enum.uniq_by(assigns.pages, &section/1) do
        key = section(page)
        {page, key, titles[key]}
      end

    assigns =
      assign(assigns,
        index: index,
        sections: sections,
        current: section(assigns.page)
      )

    ~H"""
    <nav
      id={"reader-#{@edge}"}
      class={["atlas-controls", length(@sections) > 3 && "atlas-controls-compact"]}
      aria-label={gettext("Book navigation")}
    >
      <.turn
        step="prev"
        page={if @index > 0, do: Enum.at(@pages, @index - 1)}
        iso={@iso}
        filters={@filters}
      />
      <.link
        :for={{page, key, title} <- @sections}
        class="atlas-tab"
        patch={page_path(@iso, page, @filters)}
        aria-label={title}
        title={title}
        aria-current={if key == @current, do: "location"}
      >
        <span class="atlas-ribbon" aria-hidden="true">
          <.icon :if={key == :overview} name="hero-globe-alt" class="size-6" />
          <.icon :if={key == :soul} name="hero-heart" class="size-6" />
          <.icon :if={key == :discovery} name="hero-map" class="size-6" />
          <svg
            :if={key == :essentials}
            class="size-6"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="1.5"
          >
            <rect x="2.5" y="6.5" width="19" height="14" rx="2.5" />
            <path d="M9 6.5v-2A1.5 1.5 0 0 1 10.5 3h3A1.5 1.5 0 0 1 15 4.5v2M7 6.5v14m10-14v14" />
          </svg>
          <.icon :if={key == :journals} name="hero-book-open" class="size-6" />
        </span>
      </.link>
      <span class="atlas-folio" aria-live={if @edge == "top", do: "polite"}>
        {@index + 1} / {length(@pages)}
      </span>
      <.turn step="next" page={Enum.at(@pages, @index + 1)} iso={@iso} filters={@filters} />
    </nav>
    """
  end

  defp section("overview"), do: :overview
  defp section("soul"), do: :soul
  defp section("symbols-" <> _), do: :soul
  defp section(page) when page in ["planning", "arrival"], do: :essentials
  defp section("journals" <> _), do: :journals
  defp section(_page), do: :discovery

  defp turn(assigns) do
    assigns =
      assign(
        assigns,
        :label,
        if(assigns.step == "next", do: gettext("Next page"), else: gettext("Previous page"))
      )

    ~H"""
    <.link
      :if={@page}
      patch={page_path(@iso, @page, @filters)}
      data-step={@step}
      class="atlas-turn"
      aria-label={@label}
      title={@label}
    >
      <.icon
        name={if @step == "next", do: "hero-arrow-right", else: "hero-arrow-left"}
        class="size-5"
      />
    </.link>
    <button :if={!@page} type="button" disabled class="atlas-turn" aria-label={@label}>
      <.icon
        name={if @step == "next", do: "hero-arrow-right", else: "hero-arrow-left"}
        class="size-5"
      />
    </button>
    """
  end

  defp page_path(iso, "overview", filters), do: ~p"/atlas/#{iso}?#{filters}"
  defp page_path(iso, page, filters), do: ~p"/atlas/#{iso}?#{filters ++ [page: page]}"

  attr :book, :map, required: true
  attr :essentials, :map, required: true
  attr :display_currency, :string, required: true

  def planning(assigns) do
    climate = assigns.essentials.climate
    place = climate.place || List.first(Geo.capital_names(assigns.book.country))
    assigns = assign(assigns, place: place, climate: climate, months: month_names())

    ~H"""
    <section class="atlas-leaf">
      <h1>{@book.title}</h1>
      <.visit_seasons :if={@essentials.seasons} guides={@essentials.seasons} />
      <h2 :if={!@essentials.seasons}>{gettext("Monthly weather")}</h2>
      <div>
        <h3>{@place}</h3>
        <.chart climate={@climate} months={@months} />
        <.source href="https://www.ncei.noaa.gov/products/wmo-climate-normals">
          WMO · NOAA · 1991–2020
        </.source>
      </div>
    </section>
    <section class="atlas-leaf">
      <h2>{gettext("Practical details")}</h2>
      <%= if @essentials.budget do %>
        <% {amount, slug} = @essentials.budget %>
        <div id="atlas-budget">
          <h3>{gettext("Daily budget")}</h3>
          <.money_display
            money={amount}
            display_currency={@display_currency}
            class="atlas-highlight w-fit"
          />
          <p>
            {gettext(
              "Traveler-reported average per person for lodging, food, local transport and sightseeing."
            )}
          </p>
          <.source href={"https://www.budgetyourtrip.com/" <> slug}>
            Budget Your Trip · {@essentials.budget_reviewed}
          </.source>
        </div>
      <% else %>
        <div :if={@book.country.currency_code}>
          <h3>{gettext("Currency")}</h3>
          <p>{@book.country.currency_code}</p>
        </div>
      <% end %>
      <.tipping :if={@book.country.iso in ~w(JP AT PL)} iso={@book.country.iso} />
      <.power power={@essentials.power} />
      <div :if={!@essentials.budget}>
        <h3>{gettext("Daily budget")}</h3>
        <p>—</p>
      </div>
    </section>
    """
  end

  attr :guides, :list, required: true

  defp visit_seasons(assigns) do
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    assigns = assign(assigns, locale: locale, months: month_names())

    ~H"""
    <h2>{gettext("When to visit")}</h2>
    <div id="atlas-seasons">
      <div :for={guide <- @guides}>
        <dl>
          <div :for={period <- guide["periods"]}>
            <dt>{period[@locale] || period["en"]}</dt>
            <dd>{season_dates(period, @months, @locale)}</dd>
          </div>
        </dl>
        <.source href={guide["source"]}>{guide["publisher"]}</.source>
      </div>
    </div>
    """
  end

  defp season_dates(%{"dates" => dates}, _months, locale), do: dates[locale] || dates["en"]

  defp season_dates(%{"months" => ranges}, months, _locale) do
    Enum.map_join(ranges, " · ", fn [first, last] ->
      Enum.at(months, first - 1) <> "–" <> Enum.at(months, last - 1)
    end)
  end

  defp month_names do
    [
      gettext("Jan"),
      gettext("Feb"),
      gettext("Mar"),
      gettext("Apr"),
      gettext("May"),
      gettext("Jun"),
      gettext("Jul"),
      gettext("Aug"),
      gettext("Sep"),
      gettext("Oct"),
      gettext("Nov"),
      gettext("Dec")
    ]
  end

  defp chart(assigns) do
    {temps, rain} = assigns.climate.months |> Enum.map(&elem(&1, 0)) |> Enum.unzip()
    low = min(0, Enum.min(temps))
    span = max(1, max(0, Enum.max(temps)) - low)
    assigns = assign(assigns, low: low, span: span, peak: max(1, Enum.max(rain)))

    ~H"""
    <table class={["atlas-weather", @peak >= 1000 && "atlas-heavy-rain"]}>
      <thead>
        <tr>
          <th><span class="sr-only">{gettext("Month")}</span></th>
          <th>{gettext("Mean °C")}</th>
          <th>{gettext("Precipitation, mm")}</th>
        </tr>
      </thead>
      <tbody>
        <tr :for={{{temp, mm}, i} <- @climate.months}>
          <th scope="row">{Enum.at(@months, i - 1)}</th>
          <td>
            <span>
              <i style={"margin-left: #{percent(min(0, temp) - @low, @span)}; width: #{percent(abs(temp), @span)}"}></i>
            </span>
            {decimal(temp)}
          </td>
          <td><span><i style={"width: #{percent(mm, @peak)}"}></i></span>{decimal(mm)}</td>
        </tr>
      </tbody>
    </table>
    """
  end

  defp percent(value, total), do: "#{Float.round(100 * value / total, 2)}%"
  defp decimal(n), do: Formatter.Number.to_string!(n)

  defp tipping(assigns) do
    ~H"""
    <div>
      <h3>{gettext("Tipping")}</h3>
      <%= case @iso do %>
        <% "JP" -> %>
          <p>{gettext("Restaurants generally do not expect tips.")}</p>
          <.source href="https://www.japan.travel/en/gastronomy-tourism/faq/">Japan Travel</.source>
        <% "AT" -> %>
          <p>{gettext("In Vienna, allow 5–10% for good service unless already included.")}</p>
          <.source href="https://www.wien.info/en/travel-info/tourist-info/money-needs-352200">
            Wien Tourismus
          </.source>
        <% "PL" -> %>
          <p>{gettext("A restaurant tip of about 10% is appreciated and optional.")}</p>
          <.source href="https://herway.poland.travel/travel-tips-for-poland/">Poland Travel</.source>
      <% end %>
    </div>
    """
  end

  defp power(assigns) do
    ~H"""
    <div id="atlas-power">
      <h3>{gettext("Plugs and voltage")}</h3>
      <%= if @power do %>
        <% [_, types, voltage, frequency] = @power %>
        <div class="atlas-plugs">
          <Plug.diagram :for={type <- String.split(types, ", ")} type={type} />
          <p>{voltage} · {frequency}</p>
        </div>
        <.source href="https://www.worldstandards.eu/electricity/plug-voltage-by-country/">
          WorldStandards
        </.source>
      <% else %>
        <p>—</p>
      <% end %>
    </div>
    """
  end

  attr :book, :map, required: true
  attr :essentials, :map, required: true

  def arrival(assigns) do
    assigns = assign(assigns, slug: assigns.essentials.slug, report: assigns.essentials.advisory)

    ~H"""
    <section class="atlas-leaf">
      <h1>{@book.title}</h1>
      <h2>{gettext("Entry requirements")}</h2>
      <div :for={visa <- @essentials.visas} id={"atlas-visa-#{visa.passport}"} class="atlas-visa">
        <h3>
          <.flag country={visa.passport} size={20} new_tab={false} />
          {if visa.passport == "RU", do: gettext("Russian passport"), else: gettext("German passport")}
        </h3>
        <p>{visa_text(visa.rule)}</p>
        <.source :if={visa.rule != "home"} href={visa.source}>
          {if visa.iata?, do: "IATA Travel Centre", else: gettext("Official guidance")}
          <span :if={visa.reviewed}> · {gettext("Reviewed %{date}", date: visa.reviewed)}</span>
        </.source>
      </div>
      <.visit_seasons
        :if={!@essentials.climate && @essentials.seasons}
        guides={@essentials.seasons}
      />
    </section>
    <section class="atlas-leaf">
      <h2>{gettext("Safety")}</h2>
      <div id="atlas-advice">
        <h3>{gettext("Travel advisory")}</h3>
        <%= if @report do %>
          <p
            class="atlas-risk"
            data-level={@report.level}
            data-regional={to_string(@report.regional?)}
          >
            {level(@report)}
          </p>
          <p :if={@report.regional? && @report.level != "normal"}>
            {gettext("Separate regional warnings apply.")}
          </p>
          <small>{gettext("Checked %{date}", date: @report.checked)}</small>
        <% else %>
          <p>{gettext("Check the latest guidance at the source.")}</p>
        <% end %>
        <.source href={
          if @slug, do: @essentials.advice_link <> "#risk", else: @essentials.advice_link
        }>
          {cond do
            @report && @report.regional? -> gettext("Canada’s advice by region")
            @slug -> gettext("Canada’s advice for travelers")
            true -> gettext("UK travel advice")
          end}
        </.source>
      </div>
      <div id="atlas-emergency">
        <h3>{gettext("Emergency numbers")}</h3>
        <%= if @essentials.emergency do %>
          <% {number, source} = @essentials.emergency %>
          <%= if number == :japan do %>
            <p class="atlas-number">{gettext("Police")} <strong>110</strong></p>
            <p class="atlas-number">{gettext("Fire and ambulance")} <strong>119</strong></p>
          <% else %>
            <p class="atlas-highlight">{number}</p>
          <% end %>
          <.source href={source}>{gettext("Emergency services")}</.source>
        <% else %>
          <p :if={!@slug}>—</p>
          <.source :if={@slug} href={@essentials.advice_link <> "#assistance"}>
            {gettext("Local emergency contacts")}
          </.source>
        <% end %>
      </div>
      <.power :if={!@essentials.climate} power={@essentials.power} />
    </section>
    """
  end

  defp visa_text(nil), do: "—"
  defp visa_text("home"), do: gettext("Returning citizen")
  defp visa_text("japan"), do: gettext("Apply for a visa before traveling to Japan.")
  defp visa_text("eu"), do: gettext("No visa. Bring a valid passport or national ID card.")

  defp visa_text("schengen"),
    do: gettext("Schengen visa usually required. Residence permit holders may be exempt.")

  defp visa_text("border"),
    do: gettext("Schengen visa usually required. Tourist entry may be restricted.")

  defp visa_text("poland"),
    do: gettext("Poland does not issue tourist visas to Russian citizens.")

  defp visa_text(rule) when rule in ~w(finland norway),
    do: gettext("Tourist entry is restricted.")

  defp visa_text("visa"), do: gettext("A visa is generally required.")
  defp visa_text("free"), do: gettext("Visa-free for short visits.")

  defp visa_text("turkey"),
    do: gettext("Visa-free for up to 60 days per visit.")

  defp visa_text("israel"),
    do: gettext("Visa-exempt visitors need ETA-IL approval before travel.")

  defp visa_text("eta"), do: gettext("Visa-free with prior electronic travel authorization.")

  defp visa_text("canada"),
    do: gettext("Usually visa-free for up to six months. Flying in requires an eTA.")

  defp visa_text("nzeta"),
    do: gettext("Up to three months with an NZeTA and a return or onward ticket.")

  defp visa_text("australia"), do: gettext("Get a visa or ETA before departure.")

  defp visa_text("esta"),
    do: gettext("Eligible visitors can stay up to 90 days with an e-passport and ESTA approval.")

  defp visa_text("kazakh"), do: visa_text("30")

  defp visa_text("malaysia"),
    do: gettext("Visa-free for up to three months.")

  defp visa_text("confirm30"),
    do:
      gettext(
        "Up to 30 days visa-free with proof of onward travel. Land and sea entry limits apply."
      )

  defp visa_text("angola"),
    do: gettext("Visa-free for up to 30 days per visit and 90 days per year.")

  defp visa_text("90/half"), do: gettext("Visa-free for up to 90 days in six months.")

  defp visa_text("30/annual"),
    do: gettext("Visa-free for up to 30 days per visit and 90 days per calendar year.")

  defp visa_text("30/90"),
    do: gettext("Visa-free for up to 30 days per visit and 90 days in 180.")

  defp visa_text(rule) when rule in ~w(90/year 180/year) do
    gettext("Visa-free for up to %{days} days per calendar year.",
      days: hd(String.split(rule, "/"))
    )
  end

  defp visa_text(rule) when rule in ~w(90/180 60/180 30/60) do
    [days, window] = String.split(rule, "/")
    gettext("Visa-free for up to %{days} days in %{window} days.", days: days, window: window)
  end

  defp visa_text(days) when days in ~w(14 15 30 45 60 90 120 180),
    do: gettext("Visa-free for up to %{days} days.", days: days)

  defp level(%{level: "normal", regional?: false}), do: gettext("Safe · normal precautions")

  defp level(%{level: "normal", regional?: true}),
    do: gettext("Regional warnings · normal precautions elsewhere")

  defp level(%{level: "caution"}), do: gettext("Exercise a high degree of caution.")
  defp level(%{level: "avoid_nonessential"}), do: gettext("Avoid non-essential travel.")
  defp level(%{level: "avoid"}), do: gettext("Avoid all travel.")

  attr :href, :string, required: true
  slot :inner_block, required: true

  defp source(assigns) do
    ~H"""
    <a class="atlas-citation" href={@href} target="_blank" rel="noopener noreferrer">{render_slot(
      @inner_block
    )}</a>
    """
  end
end
