defmodule HamsterTravelWeb.Accounts.ProfileHistory do
  @moduledoc false

  use HamsterTravelWeb, :html

  attr :trips, :list, required: true
  attr :spending, :list, required: true
  attr :show_spending, :boolean, required: true
  attr :currency, :string, required: true

  def yearly_statistics(assigns) do
    years = chart_years(assigns.trips ++ assigns.spending)

    assigns =
      assigns
      |> assign(:trip_rows, trip_rows(years, assigns.trips))
      |> assign(:spending_rows, spending_rows(years, assigns.spending, assigns.currency))

    ~H"""
    <section
      id="profile-history"
      class="mt-8 rounded-2xl bg-white p-4 shadow-xs sm:p-6 md:p-8 dark:bg-zinc-900"
    >
      <h2 class="text-xl font-semibold text-zinc-900 md:text-2xl dark:text-white">
        {gettext("Travel by year")}
      </h2>
      <p :if={@trips == []} class="mt-4 text-sm text-zinc-500 dark:text-zinc-400">
        {gettext("No completed trips yet.")}
      </p>
      <div :if={@trips != []} class="mt-6 space-y-8">
        <.history_chart
          id="profile-yearly-trips"
          title={gettext("Trips per year")}
          rows={@trip_rows}
          currency={@currency}
          money?={false}
        />
        <.history_chart
          :if={@show_spending}
          id="profile-yearly-spending"
          title={gettext("Spending per year")}
          rows={@spending_rows}
          currency={@currency}
          money?={true}
        />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :rows, :list, required: true
  attr :currency, :string, required: true
  attr :money?, :boolean, required: true

  defp history_chart(assigns) do
    assigns = assign(assigns, :chart, chart_data(assigns))

    ~H"""
    <section id={@id} phx-hook="ProfileHistory" data-chart={Jason.encode!(@chart)}>
      <h3 class="text-sm font-medium text-zinc-900 dark:text-white">{@title}</h3>
      <p :if={Enum.any?(@rows, & &1.partial?)} class="mt-2 text-xs text-amber-700 dark:text-amber-400">
        {gettext("Some expenses could not be converted.")}
      </p>
      <div id={"#{@id}-canvas"} phx-update="ignore" class="relative mt-4 h-72 w-full min-w-0 sm:h-80">
        <canvas data-yearly-chart role="img" aria-label={@chart.description}></canvas>
      </div>
    </section>
    """
  end

  defp chart_years([]), do: []

  defp chart_years(rows) do
    years = Enum.map(rows, & &1.year)
    Enum.to_list(Enum.min(years)..Enum.max(years))
  end

  defp trip_rows(years, trips) do
    rows = Map.new(trips, &{&1.year, &1})

    Enum.map(years, fn year ->
      row = Map.get(rows, year, %{total: 0, countries: []})

      %{
        year: year,
        total: row.total,
        partial?: false,
        entries:
          Enum.map(row.countries, fn country ->
            %{
              key: "country:#{country.iso || "unknown"}",
              label: country.name || gettext("Unspecified country"),
              value: country.count,
              partial?: false
            }
          end)
      }
    end)
  end

  defp spending_rows(years, spending, currency) do
    rows = Map.new(spending, &{&1.year, &1})

    Enum.map(years, fn year ->
      row =
        Map.get(rows, year, %{total: Money.new(currency, 0), unavailable_expenses: 0, trips: []})

      %{
        year: year,
        total: row.total,
        partial?: row.unavailable_expenses > 0,
        entries:
          Enum.map(row.trips, fn trip ->
            %{
              key: "trip:#{trip.id}",
              label: trip.name,
              value: trip.total,
              partial?: trip.unavailable > 0
            }
          end)
      }
    end)
  end

  defp chart_data(assigns) do
    series = assigns.rows |> Enum.flat_map(& &1.entries) |> Enum.uniq_by(& &1.key)

    %{
      years: Enum.map(assigns.rows, & &1.year),
      totals: Enum.map(assigns.rows, &number(&1.total)),
      partial: Enum.map(assigns.rows, & &1.partial?),
      datasets: Enum.map(series, &dataset(&1, assigns.rows)),
      money: assigns.money?,
      currency: assigns.currency,
      locale: Gettext.get_locale(HamsterTravel.Utilities.Gettext),
      total_label: gettext("Total"),
      partial_label: gettext("Partial total"),
      unavailable_label: gettext("Unavailable"),
      unit: if(assigns.money?, do: assigns.currency, else: gettext("Trips")),
      description:
        Enum.map_join(assigns.rows, "; ", &"#{&1.year}: #{value(&1.total, assigns.money?)}")
    }
  end

  defp dataset(series, rows) do
    entries = Enum.map(rows, fn row -> Enum.find(row.entries, &(&1.key == series.key)) end)

    %{
      key: series.key,
      label: series.label,
      data: Enum.map(entries, fn entry -> if entry, do: number(entry.value), else: 0 end),
      partial: Enum.map(entries, fn entry -> entry != nil && entry.partial? end)
    }
  end

  defp number(%Money{amount: amount}), do: Decimal.to_float(amount)
  defp number(nil), do: nil
  defp number(value), do: value

  defp value(nil, true), do: gettext("Unavailable")
  defp value(%Money{} = money, true), do: Formatter.format_money(money.amount, money.currency)
  defp value(count, false), do: Integer.to_string(count)
end
