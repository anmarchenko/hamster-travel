defmodule HamsterTravelWeb.Planning.FinancialReport do
  @moduledoc false

  use HamsterTravelWeb, :html

  import HamsterTravelWeb.Icons.Airplane

  attr :report, :map, required: true

  def financial_report(assigns) do
    assigns = assign(assigns, :chart, chart_data(assigns.report))

    ~H"""
    <details
      id="trip-financial-report"
      phx-hook="FinancialReport"
      phx-mounted={JS.ignore_attributes("open")}
      data-chart={Jason.encode!(@chart)}
      class="financial-report group"
    >
      <summary
        data-offline-local
        class="financial-report-summary flex cursor-pointer list-none items-center gap-3 p-4 font-semibold focus-visible:outline-primary-500 sm:px-6 [&::-webkit-details-marker]:hidden"
      >
        <.travel_wallet />
        {gettext("Financial report")}
        <.icon name="hero-chevron-right" class="ml-auto h-4 w-4 group-open:rotate-90" />
      </summary>
      <div class="financial-report-body space-y-6 p-4 sm:p-6">
        <p
          :if={@report.unavailable_count > 0}
          role="status"
          class="text-sm text-amber-700 dark:text-amber-300"
        >
          {gettext(
            "%{count} expenses could not be converted and are excluded from this report.",
            count: @report.unavailable_count
          )}
        </p>
        <dl class="grid gap-4 sm:grid-cols-3">
          <.stat
            label={
              if @report.estimated?,
                do: gettext("Estimated spending"),
                else: gettext("Total spending")
            }
            money={@report.total}
          />
          <.stat label={gettext("Average per trip day")} money={@report.daily_average} />
          <.stat label={gettext("Typical hotel night")} money={@report.typical_hotel_night} />
        </dl>
        <p :if={@report.expense_count == 0} class="text-sm text-zinc-500 dark:text-zinc-400">
          {gettext("No expenses yet. Add costs or category estimates to see your report.")}
        </p>
        <div class="grid min-w-0 gap-6 lg:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)]">
          <section class="min-w-0 space-y-3">
            <h3 class="font-semibold">{gettext("Spending by category")}</h3>
            <div
              id="financial-report-chart"
              phx-update="ignore"
              class="relative h-[400px] w-full"
            >
              <canvas data-report-chart role="img" aria-label={@chart.description}></canvas>
            </div>
          </section>
          <section class="min-w-0 space-y-3">
            <h3 class="font-semibold">{gettext("Largest expenses")}</h3>
            <ol class="space-y-3">
              <li
                :for={expense <- @report.largest}
                data-budget-family={family(expense.group)}
                class="budget-ranked-expense flex items-start justify-between gap-3"
              >
                <span class="budget-expense-stamp" aria-hidden="true">
                  <svg
                    :if={expense.food?}
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    stroke-width="1.5"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    class="h-4 w-4"
                  >
                    <path d="M3 3v4a3 3 0 0 0 6 0V3M6 3v18M18 3c-3 3-4 6-4 9h4m0-9v18" />
                  </svg>
                  <.airplane :if={expense.group == :transfers} class="h-4 w-4" />
                  <.icon
                    :if={!expense.food? && expense.group != :transfers}
                    name={family_icon(expense.group)}
                    class="h-4 w-4"
                  />
                </span>
                <div class="min-w-0 flex-1">
                  <p class="wrap-break-word font-medium">
                    {if expense.food?,
                      do: group_label(expense),
                      else: expense.name || group_label(expense)}
                  </p>
                  <p :if={!expense.food?} class="text-xs text-zinc-500 dark:text-zinc-400">
                    {group_label(expense)}
                  </p>
                  <p
                    :if={expense.estimate? && @report.estimated?}
                    class="text-xs text-zinc-500 dark:text-zinc-400"
                  >
                    {gettext("Category estimate")}
                  </p>
                </div>
                <span class="shrink-0 tabular-nums">
                  {money(Money.new(@report.currency, expense.amount))}
                </span>
              </li>
            </ol>
          </section>
        </div>
      </div>
    </details>
    """
  end

  attr :label, :string, required: true
  attr :money, :any, required: true

  defp stat(assigns) do
    ~H"""
    <div class="budget-stat">
      <dt class="text-sm text-zinc-500 dark:text-zinc-400">{@label}</dt>
      <dd class="mt-1 text-2xl font-semibold tabular-nums">{money(@money)}</dd>
    </div>
    """
  end

  defp chart_data(report) do
    %{
      labels: Enum.map(report.groups, &group_label/1),
      budget: Enum.map(report.groups, &Decimal.to_float(&1.budget.amount)),
      recorded: Enum.map(report.groups, &Decimal.to_float(&1.recorded.amount)),
      compare: Enum.map(report.groups, & &1.compare?),
      families: Enum.map(report.groups, &family(&1.key)),
      budget_label: gettext("Planned"),
      recorded_label: gettext("Actual"),
      description: Enum.map_join(report.groups, "; ", &group_description/1),
      total: Decimal.to_float(report.total.amount),
      area_note: gettext("Chart shares exclude refunds."),
      currency: report.currency,
      locale: Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    }
  end

  def travel_wallet(assigns) do
    ~H"""
    <span class="travel-wallet" aria-hidden="true">
      <svg viewBox="0 0 48 48" fill="none" class="h-9 w-9">
        <rect
          x="11"
          y="6"
          width="23"
          height="29"
          rx="4"
          transform="rotate(-12 11 6)"
          fill="currentColor"
          opacity=".2"
        />
        <path d="M17 14h12M17 19h8" stroke="currentColor" stroke-width="2" stroke-linecap="round" />
        <rect x="7" y="22" width="33" height="21" rx="6" fill="currentColor" />
        <path d="M30 28h11v9H30a4.5 4.5 0 0 1 0-9Z" fill="#fff8ed" />
        <circle cx="32" cy="32.5" r="1.6" fill="currentColor" />
        <path d="m36 7 1.2 3.8L41 12l-3.8 1.2L36 17l-1.2-3.8L31 12l3.8-1.2L36 7Z" fill="#f5b841" />
        <path d="M12 28h7" stroke="#fff8ed" stroke-width="2" stroke-linecap="round" />
      </svg>
    </span>
    """
  end

  defp family(key) when key in [:hotels, :transfers], do: "travel"
  defp family(:activities), do: "activities"
  defp family(_key), do: "other"

  defp family_icon(:hotels), do: "hero-home"
  defp family_icon(:activities), do: "hero-ticket"
  defp family_icon(:other), do: "hero-banknotes"
  defp family_icon(_key), do: "hero-sparkles"

  defp group_description(%{compare?: true} = group) do
    gettext("%{category}: planned %{planned}, actual %{actual}",
      category: group_label(group),
      planned: money(group.budget),
      actual: money(group.recorded)
    )
  end

  defp group_description(group), do: "#{group_label(group)}: #{money(group.budget)}"

  defp group_label(%{food?: true}), do: gettext("Food")
  defp group_label(%{key: {:category, _}, name: name}), do: name || gettext("Category")
  defp group_label(%{group: {:category, _}, group_name: name}), do: name || gettext("Category")
  defp group_label(%{key: key}), do: source_label(key)
  defp group_label(%{group: key}), do: source_label(key)

  defp source_label(:hotels), do: gettext("Hotels")
  defp source_label(:transfers), do: gettext("Transfers")
  defp source_label(:activities), do: gettext("Activities")
  defp source_label(:other), do: gettext("Other expenses")

  defp money(nil), do: "—"

  defp money(value),
    do: Money.to_string!(value, locale: Gettext.get_locale(HamsterTravel.Utilities.Gettext))
end
