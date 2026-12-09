defmodule HamsterTravelWeb.Accounts.ProfileRankings do
  @moduledoc false

  use HamsterTravelWeb, :html

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :rankings, :map, required: true
  attr :expanded_rankings, :any, required: true

  def ranking_header(assigns) do
    assigns = assign(assigns, :expanded?, MapSet.member?(assigns.expanded_rankings, assigns.id))

    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-3 gap-y-1">
      <h2
        id={"#{@id}-heading"}
        class="text-xl font-semibold text-zinc-900 md:text-2xl dark:text-white"
      >
        {@title}
      </h2>
      <button
        :if={Enum.any?(@rankings, fn {_key, entries} -> length(entries) > 5 end)}
        id={"#{@id}-toggle"}
        type="button"
        phx-click="toggle_ranking"
        phx-value-ranking={@id}
        aria-expanded={to_string(@expanded?)}
        aria-controls={"#{@id}-lists"}
        class="text-xs text-zinc-500 underline-offset-2 hover:text-secondary-600 hover:underline dark:text-zinc-400 dark:hover:text-secondary-400"
      >
        {if @expanded?, do: gettext("Show top 5"), else: gettext("Show top 30")}
      </button>
    </div>
    """
  end

  @spec visible_entries(list(), MapSet.t(String.t()), String.t()) :: list()
  def visible_entries(entries, expanded_rankings, id) do
    Enum.take(entries, if(MapSet.member?(expanded_rankings, id), do: 30, else: 5))
  end
end
