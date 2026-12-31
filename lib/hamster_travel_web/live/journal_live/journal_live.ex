defmodule HamsterTravelWeb.JournalLive do
  @moduledoc "Personal travel journals, one volume per completed trip."
  use HamsterTravelWeb, :live_view

  alias HamsterTravel.{Geo, Planning}
  alias HamsterTravelWeb.AtlasLive.Cover
  alias HamsterTravelWeb.Cldr
  alias HamsterTravelWeb.JournalLive.Book
  alias HamsterTravelWeb.Planning.PhotoGallery

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, active_nav: plans_nav_item(), page_title: gettext("Travel journals"))}
  end

  @impl true
  def handle_params(%{"trip_slug" => slug} = params, _, socket) do
    socket =
      if socket.assigns[:trip] && socket.assigns.trip.slug == slug do
        socket
      else
        load(socket, slug)
      end

    {:noreply, select_page(socket, params["page"])}
  end

  def handle_params(_, _, socket) do
    volumes =
      socket.assigns.current_user
      |> Planning.list_journals()
      |> Enum.with_index(1)
      |> Enum.reverse()

    {:noreply, assign(socket, volumes: volumes, trip: nil)}
  end

  defp load(socket, slug) do
    {trip, entries} = Planning.fetch_journal!(socket.assigns.current_user, slug)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "journal:#{trip.id}")
      Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")
    end

    assign(socket,
      trip: trip,
      entries: entries,
      doc: Book.document(trip),
      pages: Book.pages(trip),
      countries: Book.countries(trip),
      page_title: trip.name
    )
  end

  defp select_page(socket, key) do
    pages = socket.assigns.pages
    index = Enum.find_index(pages, &(&1.key == key)) || 0

    assign(socket,
      index: index,
      page: Enum.at(pages, index),
      prev: if(index > 0, do: Enum.at(pages, index - 1)),
      next: Enum.at(pages, index + 1),
      editing: false
    )
  end

  @impl true
  def handle_event("turn", %{"page" => key}, socket) do
    {:noreply, push_patch(socket, to: page_path(socket.assigns.trip, key))}
  end

  def handle_event("write", _, %{assigns: %{page: %{kind: :day}}} = socket) do
    {:noreply, assign(socket, editing: true)}
  end

  def handle_event("cancel", _, socket), do: {:noreply, assign(socket, editing: false)}

  def handle_event(
        "save",
        %{"body" => body},
        %{assigns: %{page: %{kind: :day, index: day}}} = socket
      ) do
    %{trip: trip, current_user: user, entries: entries} = socket.assigns

    case Planning.write_journal_entry(user, trip.id, day, body) do
      :ok ->
        text = String.trim(body)
        entries = if text == "", do: Map.delete(entries, day), else: Map.put(entries, day, text)
        {:noreply, assign(socket, entries: entries, editing: false)}

      :error ->
        {:noreply, put_flash(socket, :error, gettext("Could not save your journal entry."))}
    end
  end

  @impl true
  def handle_info({[kind, _], _}, %{assigns: %{trip: trip}} = socket)
      when kind in [:photo, :trip, :journal] and not is_nil(trip) do
    {trip, entries} = Planning.fetch_journal!(socket.assigns.current_user, trip.slug)

    updated =
      socket
      |> assign(
        trip: trip,
        entries: entries,
        doc: Book.document(trip),
        countries: Book.countries(trip),
        pages: Book.pages(trip)
      )
      |> select_page(socket.assigns.page.key)

    {:noreply, assign(updated, editing: socket.assigns.editing)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  defp page_path(trip, "route"), do: ~p"/journals/#{trip.slug}"
  defp page_path(trip, page), do: ~p"/journals/#{trip.slug}?page=#{page}"

  defp cover(trip) do
    case Book.countries(trip) do
      [country | _] -> {Cover.scene(country.iso), Cover.style(%{country: country})}
      [] -> {"islands", "--cloth: #235154; --sky: #e8dfc7"}
    end
  end

  attr :trip, :any, required: true
  attr :data, :map, required: true
  attr :side, :string, required: true
  attr :width, :integer, default: 100
  attr :class, :string, default: nil

  defp art(assigns) do
    ~H"""
    <img
      :if={@data[@side]}
      src={Book.art(@trip, @data[@side])}
      class={["journal-sketch", @class]}
      style={"width: #{@data[@side <> "_width"] || @width}%"}
      alt=""
    />
    """
  end

  attr :data, :map, required: true

  defp credit(assigns) do
    ~H"""
    <a
      :if={@data["source"]}
      class="journal-credit"
      href={@data["source"]}
      target="_blank"
      rel="noopener noreferrer"
    >{@data["credit"] || URI.parse(@data["source"]).host}</a>
    """
  end

  defp manual_entry(assigns) do
    ~H"""
    <.modal id="journal-editor" show on_cancel={JS.push("cancel")} padding_class="p-6 sm:p-10">
      <form phx-submit="save" id="journal-form">
        <h2 class="font-semibold" id="journal-editor-title">{@page.date} · {@page.heading}</h2>
        <label for="journal-body" class="block text-sm my-3">{gettext("Only you can read this entry.")}</label>
        <textarea
          id="journal-body"
          name="body"
          autofocus
          rows="8"
          maxlength="2000"
          class="block w-full rounded-lg dark:bg-zinc-900"
          placeholder={gettext("What do you want to remember?")}
        >{@entry}</textarea>
        <div class="mt-4 flex justify-end items-center gap-5">
          <button type="button" phx-click="cancel">{gettext("Cancel")}</button>
          <.button type="submit">{gettext("Save")}</.button>
        </div>
      </form>
    </.modal>
    """
  end

  defp spread_navigation(assigns) do
    ~H"""
    <nav class="journal-turns" aria-label={gettext("Book navigation")}>
      <.link
        :if={@prev}
        patch={page_path(@trip, @prev.key)}
        data-step="prev"
        aria-label={gettext("Previous page")}
      >
        <.icon name="hero-arrow-left" class="size-5" />
      </.link>
      <button :if={!@prev} disabled aria-label={gettext("Previous page")}><.icon
        name="hero-arrow-left"
        class="size-5"
      /></button>
      <form id="journal-contents" phx-change="turn">
        <select name="page" aria-label={gettext("Contents")}>
          <option :for={item <- @pages} value={item.key} selected={item.key == @page.key}>
            {item.title}
          </option>
        </select>
      </form>
      <span aria-live="polite">{@index + 1} / {length(@pages)}</span>
      <.link
        :if={@next}
        patch={page_path(@trip, @next.key)}
        data-step="next"
        aria-label={gettext("Next page")}
      >
        <.icon name="hero-arrow-right" class="size-5" />
      </.link>
      <button :if={!@next} disabled aria-label={gettext("Next page")}><.icon
        name="hero-arrow-right"
        class="size-5"
      /></button>
    </nav>
    """
  end
end
