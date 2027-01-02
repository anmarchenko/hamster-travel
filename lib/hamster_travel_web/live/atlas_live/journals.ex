defmodule HamsterTravelWeb.AtlasLive.Journals do
  @moduledoc "The reader's own journals at the end of a country guide."
  use HamsterTravelWeb, :html

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravelWeb.JournalLive.Book

  def spreads(user, iso) do
    user
    |> Planning.country_journal_index(iso)
    |> Enum.chunk_every(2)
    |> Enum.with_index(1)
    |> Enum.map(fn {pair, index} ->
      page = if index == 1, do: "journals", else: "journals-#{index}"
      {page, pair}
    end)
  end

  def volumes(user, spreads, page) do
    case List.keyfind(spreads, page, 0) do
      nil ->
        []

      {_, pair} ->
        numbers = Map.new(pair)

        user
        |> Planning.list_journals(Map.keys(numbers))
        |> Enum.reverse()
        |> Enum.map(&{&1, numbers[&1.id]})
    end
  end

  defp places(trip, iso) do
    trip
    |> Book.destinations()
    |> Enum.filter(&(&1.city.country_code == iso))
    |> Enum.uniq_by(& &1.city_id)
    |> Enum.map_join(" · ", &Geo.city_name(&1.city))
  end

  attr :book, :map, required: true
  attr :volumes, :list, required: true

  def spread(assigns) do
    ~H"""
    <h1 class="sr-only">{@book.title} · {gettext("Travel journals")}</h1>
    <.link
      :for={{trip, number} <- @volumes}
      navigate={~p"/journals/#{trip.slug}"}
      class={["atlas-landmark atlas-journal", length(@volumes) == 1 && "landmark-solo"]}
    >
      <div class="journal-volume">
        <Book.volume trip={trip} number={number} />
      </div>
      <div class="atlas-journal-details">
        <p class="landmark-location">{@book.title}</p>
        <h2>{get_in(Book.document(trip), ["opening", "title"]) || trip.name}</h2>
        <p>{Formatter.date_range(trip.start_date, trip.end_date)}</p>
        <p class="atlas-journal-places">{places(trip, @book.country.iso)}</p>
        <span class="atlas-journal-open">
          {gettext("Open journal")} <.icon name="hero-arrow-right" class="size-4" />
        </span>
      </div>
    </.link>
    """
  end
end
