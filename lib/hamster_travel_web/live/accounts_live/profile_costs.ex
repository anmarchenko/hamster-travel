defmodule HamsterTravelWeb.Accounts.ProfileCosts do
  @moduledoc false

  use HamsterTravelWeb, :html

  import HamsterTravelWeb.Accounts.ProfileRankings

  attr :rankings, :map, required: true
  attr :currency, :string, required: true
  attr :expanded_rankings, :any, required: true

  def cost_highlights(assigns) do
    ~H"""
    <section
      id="profile-item-costs"
      aria-labelledby="profile-item-costs-heading"
      class="mt-8 rounded-2xl bg-white p-4 shadow-xs sm:p-6 md:p-8 dark:bg-zinc-900"
    >
      <.ranking_header
        id="profile-item-costs"
        title={gettext("Hotels and activities")}
        rankings={@rankings}
        expanded_rankings={@expanded_rankings}
      />
      <% groups = [
        %{
          key: :hotels,
          title: gettext("Most expensive hotels per night"),
          empty: gettext("No comparable hotel costs.")
        },
        %{
          key: :activities,
          title: gettext("Most expensive activities"),
          empty: gettext("No comparable activity costs.")
        }
      ] %>
      <div id="profile-item-costs-lists" class="mt-6 grid grid-cols-1 gap-x-10 gap-y-8 md:grid-cols-2">
        <section :for={group <- groups} id={"profile-top-#{group.key}"} class="min-w-0">
          <h3 class="text-sm font-medium text-zinc-900 dark:text-white">{group.title}</h3>
          <p :if={@rankings[group.key] == []} class="mt-3 text-sm text-zinc-500 dark:text-zinc-400">
            {group.empty}
          </p>
          <ol
            :if={@rankings[group.key] != []}
            id={"profile-top-#{group.key}-list"}
            class="mt-3 divide-y divide-zinc-100 dark:divide-zinc-800"
          >
            <li
              :for={
                {item, rank} <-
                  Enum.with_index(
                    visible_entries(
                      @rankings[group.key],
                      @expanded_rankings,
                      "profile-item-costs"
                    ),
                    1
                  )
              }
              class="flex items-start gap-3 py-3"
              data-cost-id={item.id}
            >
              <span
                class="w-5 shrink-0 pt-0.5 text-xs tabular-nums text-zinc-400 dark:text-zinc-500"
                aria-hidden="true"
              >{rank}</span>
              <div class="min-w-0 flex-1">
                <.link
                  :if={group.key == :hotels && item.link != nil}
                  href={item.link}
                  target="_blank"
                  rel="noopener noreferrer"
                  title={item.name}
                  class="block truncate text-sm font-medium text-zinc-700 hover:text-secondary-600 dark:text-zinc-200 dark:hover:text-secondary-400"
                >
                  {item.name}
                </.link>
                <span
                  :if={group.key == :hotels && item.link == nil}
                  title={item.name}
                  class="block truncate text-sm font-medium text-zinc-700 dark:text-zinc-200"
                >
                  {item.name}
                </span>
                <.link
                  :if={group.key == :activities}
                  navigate={~p"/trips/#{item.trip_slug}?tab=activities"}
                  title={item.name}
                  class="block truncate text-sm font-medium text-zinc-700 hover:text-secondary-600 dark:text-zinc-200 dark:hover:text-secondary-400"
                >
                  {item.name}
                </.link>
                <div
                  :if={group.key == :hotels}
                  class="mt-1 flex flex-wrap items-center gap-2 text-xs text-zinc-500 dark:text-zinc-400"
                >
                  <span
                    :if={item.country_iso}
                    title={item.country_name}
                    data-hotel-country={item.country_iso}
                  >
                    <.flag size={20} country={item.country_iso} />
                  </span>
                  <span>{item.nights} {ngettext("night", "nights", item.nights)}<span :if={item.year}> · {item.year}</span></span>
                </div>
                <p
                  :if={group.key == :activities}
                  class="mt-1 truncate text-xs text-zinc-500 dark:text-zinc-400"
                  title={item.trip_name}
                >
                  {item.trip_name}<span :if={item.year}> · {item.year}</span>
                </p>
              </div>
              <div class="shrink-0 text-right">
                <.money_display
                  money={item.amount}
                  display_currency={@currency}
                  class="text-sm font-medium tabular-nums text-zinc-900 dark:text-white"
                />
                <p :if={group.key == :hotels} class="mt-1 text-xs text-zinc-500 dark:text-zinc-400">
                  {gettext("per night")}
                </p>
              </div>
            </li>
          </ol>
        </section>
      </div>
    </section>
    """
  end
end
