defmodule HamsterTravelWeb.LocationInput do
  @moduledoc "A free-text form input with optional, server-backed location suggestions."
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Places
  alias HamsterTravel.Places.PlaceSuggestion

  attr :field, Phoenix.HTML.FormField, required: true
  attr :form_name, :string, values: ["activity", "accommodation", "transfer"], default: "activity"

  attr :purpose, :atom,
    values: [
      :activity,
      :accommodation,
      :airport,
      :train_station,
      :bus_station,
      :ferry_terminal,
      :transfer
    ],
    default: :activity

  attr :name_only, :boolean, default: false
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
      data-query={@query}
      data-revision={@revision}
      data-search-phase={if @refining, do: "loading", else: if(@searched, do: "full", else: "idle")}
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
        aria-busy={to_string(@refining)}
        aria-controls={"#{@id}-suggestions"}
        aria-describedby={@error && "#{@id}-status"}
      />
      <div
        :if={@suggestions != [] || @searched || @refining}
        data-location-results
        data-location-empty={to_string(@suggestions == [])}
        class="absolute inset-x-0 top-full z-50 mt-1 overflow-hidden rounded-md border border-zinc-200 bg-white shadow-lg dark:border-zinc-700 dark:bg-zinc-900"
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
              <span class="block font-medium text-zinc-900 dark:text-zinc-100">{suggestion.name}</span>
              <span :if={!@name_only} class="block text-xs text-zinc-500 dark:text-zinc-400">{suggestion_detail(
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
          {cond do
            @worldwide && @name_only -> gettext("Search nearby")
            @worldwide -> gettext("Search trip destinations")
            true -> gettext("Search worldwide")
          end}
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
    assigns = assigns |> Map.put_new(:form_name, "activity") |> Map.put_new(:purpose, :activity)
    assigns = Map.put_new(assigns, :name_only, false)
    assigns = Map.put_new(assigns, :country_codes, [])
    assigns = Map.put_new(assigns, :city, nil)
    previous_value = socket.assigns[:field] && socket.assigns.field.value

    previous_context =
      {socket.assigns[:bias], socket.assigns[:country_codes] || [], socket.assigns[:city],
       socket.assigns[:purpose]}

    value = to_string(assigns.field.value || "")

    socket =
      socket
      |> assign(assigns)
      |> assign_new(:query, fn -> value end)
      |> assign_new(:revision, fn -> 0 end)
      |> assign_new(:suggestions, fn -> [] end)
      |> assign_new(:prefix_results, fn -> [] end)
      |> assign_new(:full_results, fn -> [] end)
      |> assign_new(:pending_lookups, fn -> [] end)
      |> assign_new(:lookup_failed, fn -> false end)
      |> assign_new(:refining, fn -> false end)
      |> assign_new(:searched, fn -> false end)
      |> assign_new(:active_query, fn -> false end)
      |> assign_new(:worldwide, fn -> false end)
      |> assign_new(:preferred_language, fn -> nil end)
      |> assign_new(:error, fn -> false end)
      |> assign(:search_available, assigns.search_enabled && Places.available?())

    # Form validation may arrive after the lookup for the same typed value.
    changed_value? = previous_value != assigns.field.value && socket.assigns.query != value

    changed_context? =
      previous_context != {assigns.bias, assigns.country_codes, assigns.city, assigns.purpose}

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
      lookups =
        case {socket.assigns.mode, socket.assigns.purpose} do
          {:place, purpose} when purpose in [:activity, :accommodation] ->
            [:suggestions, :place_search]

          {:place, _} ->
            [:place_search]

          _ ->
            [:suggestions]
        end

      socket = assign(socket, active_query: true, refining: true, pending_lookups: lookups)
      {:noreply, Enum.reduce(lookups, socket, &start_lookup(&2, &1))}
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
         {:ok, form_params} <- decode_form(params["form"], socket.assigns.form_name) do
      suggestion = %{
        suggestion
        | name: PlaceSuggestion.selected_name(suggestion, socket.assigns.purpose)
      }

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

  def handle_async(kind, {:exit, _reason}, socket) when kind in [:suggestions, :place_search] do
    if kind in socket.assigns.pending_lookups,
      do: {:noreply, apply_results(socket, kind, {:error, :provider_error})},
      else: {:noreply, socket}
  end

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
      pending_lookups: [],
      lookup_failed: false,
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
      purpose: socket.assigns.purpose,
      bias: if(socket.assigns.worldwide, do: nil, else: socket.assigns.bias),
      country_codes: if(socket.assigns.worldwide, do: [], else: socket.assigns.country_codes),
      city: if(socket.assigns.worldwide, do: nil, else: socket.assigns.city),
      language:
        socket.assigns.preferred_language || Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    ]
  end

  defp apply_results(socket, kind, {:ok, results}) do
    field = if kind == :place_search, do: :full_results, else: :prefix_results
    socket = assign(socket, field, results)

    socket =
      if Enum.any?(results, &(&1.language == "en")),
        do: assign(socket, :preferred_language, "en"),
        else: socket

    complete_lookup(socket, kind)
  end

  defp apply_results(socket, kind, {:error, _}) do
    socket |> assign(:lookup_failed, true) |> complete_lookup(kind)
  end

  defp complete_lookup(socket, kind) do
    pending = List.delete(socket.assigns.pending_lookups, kind)
    socket = assign(socket, :pending_lookups, pending)

    if pending == [] do
      suggestions =
        if socket.assigns.mode == :place,
          do:
            PlaceSuggestion.merge(
              socket.assigns.full_results,
              socket.assigns.prefix_results,
              socket.assigns.purpose,
              Keyword.put(search_options(socket), :query, socket.assigns.query)
            ),
          else: socket.assigns.prefix_results

      suggestions =
        if socket.assigns.name_only,
          do: Enum.uniq_by(suggestions, &String.downcase(String.trim(&1.name))),
          else: suggestions

      assign(socket,
        suggestions: suggestions,
        refining: false,
        searched: true,
        error: socket.assigns.lookup_failed && suggestions == []
      )
    else
      socket
    end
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

  defp suggestion_icon(_suggestion, :address), do: "hero-map-pin"

  defp suggestion_icon(suggestion, :place) do
    category = suggestion.category || ""
    categories = String.split(category, ";", trim: true)

    cond do
      Enum.any?(categories, &String.starts_with?(&1, "airport")) ->
        "hero-paper-airplane"

      Enum.any?(categories, &String.starts_with?(&1, "public_transport.train")) ->
        "hero-building-office-2"

      Enum.any?(categories, &String.starts_with?(&1, "public_transport.bus")) ->
        "hero-truck"

      Enum.any?(
        categories,
        &String.starts_with?(&1, ["public_transport.ferry", "man_made.pier", "maritime"])
      ) ->
        "hero-lifebuoy"

      true ->
        case place_category(category) do
          {_label, icon} -> icon
          nil -> "hero-map-pin"
        end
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

  defp decode_form(encoded, form_name)
       when is_binary(encoded) and byte_size(encoded) <= 500_000 do
    case Plug.Conn.Query.decode(encoded) do
      %{^form_name => params} when is_map(params) -> {:ok, params}
      _ -> {:error, :invalid_form}
    end
  rescue
    Plug.Conn.InvalidQueryError -> {:error, :invalid_form}
  end

  defp decode_form(_, _), do: {:error, :invalid_form}
end
