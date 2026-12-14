defmodule HamsterTravelWeb.LocationInput do
  @moduledoc "A free-text form input with optional, server-backed location suggestions."
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Places
  alias HamsterTravel.Places.PlaceSuggestion

  attr :field, Phoenix.HTML.FormField, required: true
  attr :mode, :atom, values: [:place, :address], required: true
  attr :label, :string, required: true
  attr :placeholder, :string, default: ""
  attr :required, :boolean, default: false
  attr :bias, :any, default: nil
  attr :country_codes, :list, default: []
  attr :city, :string, default: nil
  attr :search_enabled, :boolean, default: true
  attr :on_select, :any, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="LocationInput"
      phx-target={@myself}
      class="relative"
      data-search-enabled={to_string(@search_available)}
      data-refine-enabled={to_string(@mode == :place)}
      data-query={@query}
      data-revision={@revision}
      data-search-phase={if @full_done, do: "full", else: "prefix"}
    >
      <.field
        field={@field}
        type="text"
        label={@label}
        placeholder={@placeholder}
        required={@required}
        wrapper_class="mb-0"
        autocomplete="off"
        role="combobox"
        aria-autocomplete="list"
        aria-expanded="false"
        aria-controls={"#{@id}-suggestions"}
        aria-describedby={@error && "#{@id}-status"}
      />
      <div
        :if={@suggestions != [] || @searched || @refining}
        data-location-results
        data-location-empty={to_string(@suggestions == [])}
        class={[
          @suggestions != [] && "absolute inset-x-0 top-full z-50 shadow-lg",
          "mt-1 overflow-hidden rounded-md border border-zinc-200 bg-white dark:border-zinc-700 dark:bg-zinc-900"
        ]}
      >
        <div
          id={"#{@id}-suggestions"}
          role="listbox"
          aria-label={gettext("Location suggestions")}
          class="max-h-56 overflow-y-auto overscroll-contain"
        >
          <button
            :for={{suggestion, index} <- Enum.with_index(@suggestions)}
            id={"#{@id}-option-#{index}"}
            type="button"
            tabindex="-1"
            role="option"
            aria-selected="false"
            data-location-option={index}
            data-location-key={PlaceSuggestion.key(suggestion)}
            data-label={if @mode == :place, do: suggestion.name, else: suggestion.address}
            class="flex w-full items-start gap-3 px-3 py-2 text-left text-sm hover:bg-primary-50 dark:hover:bg-zinc-800"
          >
            <.icon
              name={suggestion_icon(suggestion, @mode)}
              class="mt-0.5 h-5 w-5 shrink-0 text-zinc-500 dark:text-zinc-400"
              aria-hidden="true"
            />
            <span class="min-w-0 break-words">
              <span class="block font-medium text-zinc-900 dark:text-zinc-100">{suggestion_name(
                suggestion
              )}</span>
              <span class="block text-xs text-zinc-500 dark:text-zinc-400">{suggestion_detail(
                suggestion,
                @mode
              )}</span>
            </span>
          </button>
        </div>
        <p
          :if={@refining && @suggestions == []}
          role="status"
          class="px-3 py-2 text-sm text-zinc-500 dark:text-zinc-400"
        >
          {gettext("Searching…")}
        </p>
        <p
          :if={@suggestions == [] && !@error && !@refining}
          role="status"
          class="px-3 py-2 text-sm text-zinc-500 dark:text-zinc-400"
        >
          {if @mode == :address,
            do: gettext("No address matches. You can enter the address manually."),
            else: gettext("No places found.")}
        </p>
        <button
          :if={@country_codes != []}
          type="button"
          phx-click="toggle_scope"
          phx-target={@myself}
          data-location-scope
          class="block w-full border-t border-zinc-200 px-3 py-2 text-left text-xs text-primary-600 hover:bg-primary-50 dark:border-zinc-700 dark:text-primary-400 dark:hover:bg-zinc-800"
        >
          {if @worldwide, do: gettext("Search trip destinations"), else: gettext("Search worldwide")}
        </button>
      </div>
      <p
        :if={@error}
        id={"#{@id}-status"}
        role="status"
        class="mt-1 text-xs text-zinc-500 dark:text-zinc-400"
      >
        {gettext("Search is unavailable. You can still enter text.")}
      </p>
    </div>
    """
  end

  @impl true
  def update(assigns, socket) do
    assigns = Map.put_new(assigns, :country_codes, [])
    assigns = Map.put_new(assigns, :city, nil)
    previous_value = socket.assigns[:field] && socket.assigns.field.value

    previous_context =
      {socket.assigns[:bias], socket.assigns[:country_codes] || [], socket.assigns[:city]}

    value = to_string(assigns.field.value || "")

    socket =
      socket
      |> assign(assigns)
      |> assign_new(:query, fn -> value end)
      |> assign_new(:revision, fn -> 0 end)
      |> assign_new(:suggestions, fn -> [] end)
      |> assign_new(:prefix_results, fn -> [] end)
      |> assign_new(:full_results, fn -> [] end)
      |> assign_new(:full_done, fn -> false end)
      |> assign_new(:refining, fn -> false end)
      |> assign_new(:searched, fn -> false end)
      |> assign_new(:active_query, fn -> false end)
      |> assign_new(:worldwide, fn -> false end)
      |> assign_new(:preferred_language, fn -> nil end)
      |> assign_new(:error, fn -> false end)
      |> assign(:search_available, assigns.search_enabled && Places.available?())

    # Form validation may arrive after the lookup for the same typed value.
    changed_value? = previous_value != assigns.field.value && socket.assigns.query != value
    changed_context? = previous_context != {assigns.bias, assigns.country_codes, assigns.city}

    socket =
      if changed_value? || changed_context? do
        socket = socket |> reset_search() |> assign(:query, value)

        if changed_context?,
          do: assign(socket, worldwide: false, preferred_language: nil),
          else: socket
      else
        socket
      end

    {:ok, socket}
  end

  @impl true
  def handle_event("suggest", %{"query" => query, "revision" => revision}, socket)
      when is_binary(query) and is_integer(revision) and revision >= 0 do
    socket = socket |> reset_search() |> assign(query: query, revision: revision)

    if socket.assigns.search_available && String.length(query) in 3..256 do
      {:noreply, socket |> assign(:active_query, true) |> start_lookup(:suggestions)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("refine", %{"query" => query, "revision" => revision}, socket) do
    if socket.assigns.mode == :place && current_query?(socket, query, revision) do
      {:noreply, socket |> assign(:refining, true) |> start_lookup(:place_search)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle_scope", _params, socket) do
    if socket.assigns.search_available && socket.assigns.country_codes != [] do
      {:noreply,
       socket
       |> reset_search()
       |> assign(:worldwide, !socket.assigns.worldwide)
       |> assign(:preferred_language, nil)
       |> push_event("location_scope_changed", %{id: socket.assigns.id})}
    else
      {:noreply, socket}
    end
  end

  def handle_event("dismiss", _params, socket) do
    empty? = socket.assigns.searched && socket.assigns.suggestions == []
    error? = empty? && socket.assigns.error
    {:noreply, socket |> reset_search() |> assign(searched: empty?, error: error?)}
  end

  def handle_event("select_location", params, socket) do
    with true <- current_query?(socket, params["query"], params["revision"]),
         key when is_binary(key) <- params["key"],
         suggestion when not is_nil(suggestion) <-
           Enum.find(socket.assigns.suggestions, &(PlaceSuggestion.key(&1) == key)),
         {:ok, form_params} <- decode_form(params["form"]) do
      socket.assigns.on_select.(%{
        suggestion: suggestion,
        mode: socket.assigns.mode,
        params: form_params
      })

      value = if socket.assigns.mode == :place, do: suggestion.name, else: suggestion.address

      {:noreply,
       socket
       |> reset_search()
       |> assign(:query, value)
       |> push_event("location_input_value", %{id: socket.assigns.id, value: value})}
    else
      _ -> {:noreply, socket}
    end
  end

  @impl true
  def handle_async(kind, {:ok, {query, revision, scope, result}}, socket)
      when kind in [:suggestions, :place_search] do
    if current_query?(socket, query, revision) && same_scope?(scope, search_options(socket)) do
      {:noreply, apply_results(socket, kind, result)}
    else
      {:noreply, socket}
    end
  end

  def handle_async(kind, {:exit, _reason}, socket) when kind in [:suggestions, :place_search],
    do: {:noreply, assign(socket, :refining, false)}

  defp current_query?(socket, query, revision) do
    socket.assigns.search_available && socket.assigns.active_query &&
      query == socket.assigns.query && revision == socket.assigns.revision
  end

  defp same_scope?(left, right),
    do: Keyword.drop(left, [:language]) == Keyword.drop(right, [:language])

  defp reset_search(socket) do
    socket
    |> cancel_async(:suggestions)
    |> cancel_async(:place_search)
    |> assign(
      suggestions: [],
      prefix_results: [],
      full_results: [],
      full_done: false,
      refining: false,
      searched: false,
      active_query: false,
      error: false
    )
  end

  defp start_lookup(socket, kind) do
    query = socket.assigns.query
    revision = socket.assigns.revision
    options = search_options(socket)
    operation = lookup_operation(kind, socket.assigns.mode)

    start_async(socket, kind, fn ->
      {query, revision, options, apply(Places, operation, [query, options])}
    end)
  end

  defp lookup_operation(:place_search, :place), do: :search_places
  defp lookup_operation(:suggestions, :place), do: :suggest_places
  defp lookup_operation(:suggestions, :address), do: :suggest_addresses

  defp search_options(socket) do
    [
      bias: if(socket.assigns.worldwide, do: nil, else: socket.assigns.bias),
      country_codes: if(socket.assigns.worldwide, do: [], else: socket.assigns.country_codes),
      city: if(socket.assigns.worldwide, do: nil, else: socket.assigns.city),
      language:
        socket.assigns.preferred_language || Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    ]
  end

  defp apply_results(socket, kind, {:ok, results}) do
    field = if kind == :place_search, do: :full_results, else: :prefix_results
    socket = socket |> assign(field, results) |> assign(searched: true, error: false)

    socket =
      if kind == :place_search, do: assign(socket, full_done: true, refining: false), else: socket

    socket =
      if Enum.any?(results, &(&1.language == "en")),
        do: assign(socket, :preferred_language, "en"),
        else: socket

    suggestions =
      if socket.assigns.mode == :place,
        do: PlaceSuggestion.merge(socket.assigns.full_results, socket.assigns.prefix_results),
        else: results

    assign(socket, :suggestions, suggestions)
  end

  defp apply_results(socket, kind, {:error, _}) do
    socket =
      if kind == :place_search, do: assign(socket, full_done: true, refining: false), else: socket

    assign(socket, searched: true, error: socket.assigns.suggestions == [])
  end

  defp suggestion_detail(suggestion, mode) do
    type = if mode == :place, do: place_type(suggestion.category)

    language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    address =
      PlaceSuggestion.readable_address(suggestion.address_details || suggestion.address, language)

    [type, address]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  defp suggestion_name(suggestion) do
    language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    if PlaceSuggestion.needs_name_fallback?(suggestion.name, language) do
      "#{place_type(suggestion.category) || gettext("Place")} · #{gettext("Name translation unavailable")}"
    else
      suggestion.name
    end
  end

  defp suggestion_icon(_suggestion, :address), do: "hero-map-pin"

  defp suggestion_icon(suggestion, :place) do
    case place_category(suggestion.category) do
      {_label, icon} -> icon
      nil -> "hero-map-pin"
    end
  end

  defp place_type(category) do
    case place_category(category) do
      {label, _icon} -> label
      nil -> nil
    end
  end

  defp place_category(nil), do: nil

  defp place_category(category) do
    types = [
      {"entertainment.museum", gettext("Museum"), "hero-building-library"},
      {"entertainment.theme_park", gettext("Theme park"), "hero-ticket"},
      {"tourism.sights.castle", gettext("Palace / castle"), "hero-building-library"},
      {"tourism.sights.tower", gettext("Tower"), "hero-building-office"},
      {"tourism.attraction.viewpoint", gettext("Viewpoint"), "hero-eye"},
      {"tourism.attraction.artwork", gettext("Artwork"), "hero-photo"},
      {"tourism.sights.place_of_worship", gettext("Place of worship"), "hero-building-library"},
      {"tourism.sights.memorial", gettext("Monument"), "hero-building-library"},
      {"tourism.information", gettext("Tourist information"), "hero-information-circle"},
      {"healthcare.pharmacy", gettext("Pharmacy"), "hero-plus-circle"},
      {"commercial.health_and_beauty.pharmacy", gettext("Pharmacy"), "hero-plus-circle"},
      {"commercial.shopping_mall", gettext("Shopping centre"), "hero-shopping-bag"},
      {"catering.restaurant", gettext("Restaurant"), "hero-fire"},
      {"catering.cafe", gettext("Café"), "hero-cake"},
      {"accommodation", gettext("Accommodation"), "hero-home-modern"},
      {"leisure.park", gettext("Park"), "hero-sun"},
      {"leisure.playground", gettext("Playground"), "hero-puzzle-piece"},
      {"tourism", gettext("Attraction"), "hero-camera"},
      {"commercial", gettext("Shop"), "hero-shopping-bag"}
    ]

    Enum.find_value(types, fn {prefix, label, icon} ->
      if Enum.any?(String.split(category, ";"), &String.starts_with?(&1, prefix)),
        do: {label, icon}
    end)
  end

  defp decode_form(encoded) when is_binary(encoded) and byte_size(encoded) <= 500_000 do
    case Plug.Conn.Query.decode(encoded) do
      %{"activity" => params} when is_map(params) -> {:ok, params}
      _ -> {:error, :invalid_form}
    end
  rescue
    Plug.Conn.InvalidQueryError -> {:error, :invalid_form}
  end

  defp decode_form(_), do: {:error, :invalid_form}
end
