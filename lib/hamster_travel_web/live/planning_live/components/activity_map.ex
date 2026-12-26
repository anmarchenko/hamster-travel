defmodule HamsterTravelWeb.Planning.ActivityMap do
  @moduledoc "Map planner with an independent day sidebar and contextual itinerary pins."
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Planning
  alias HamsterTravelWeb.Planning.ActivityForm

  @impl true
  def update(assigns, socket) do
    projection = Planning.activity_map(assigns.trip, assigns.params)
    selected = socket.assigns[:selected]

    selected =
      if Enum.any?(projection.activities, &("activity-#{&1.id}" == selected)), do: selected

    options = Application.get_env(:hamster_travel, :mapbox, [])

    {:ok,
     socket
     |> assign(assigns)
     |> assign_new(:error, fn -> nil end)
     |> assign(
       projection: projection,
       selected: selected,
       map_token: options[:access_token],
       map_style: options[:planning_style_url] || "mapbox://styles/mapbox/streets-v12"
     )}
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, editing: map_form?(assigns.open_form), snapshot: snapshot(assigns))

    ~H"""
    <div
      id={@id}
      class={["activity-map-planner", @editing && "is-editing"]}
      phx-hook="ActivityMap"
      data-snapshot={Jason.encode!(@snapshot)}
      data-mapbox-access-token={@map_token || ""}
      data-mapbox-style-url={@map_style}
      data-target={@myself}
    >
      <aside class="activity-map-sidebar" aria-label={gettext("Day activities")}>
        <p :if={@error} role="alert" class="mx-3 mt-3 text-sm text-red-600 dark:text-red-400">
          {@error}
        </p>
        <div class="activity-map-day-nav">
          <button
            type="button"
            phx-click="map_day"
            phx-target={@myself}
            phx-value-day={adjacent_day(@projection, -1)}
            disabled={@open_form != nil || adjacent_day(@projection, -1) == nil}
            aria-label={gettext("Previous day")}
          ><.icon name="hero-chevron-left" class="h-4 w-4" /></button>
          <form id="activity-map-sidebar-day-form" phx-change="map_day" phx-target={@myself}>
            <label class="sr-only" for="activity-map-sidebar-day">{gettext("Activity list day")}</label>
            <select id="activity-map-sidebar-day" name="day" disabled={@open_form != nil}>
              <option
                :for={day <- @projection.sidebar_days}
                value={day + 1}
                selected={day == @projection.day}
              >
                {day_label(@trip, day)}
              </option>
            </select>
          </form>
          <button
            type="button"
            phx-click="map_day"
            phx-target={@myself}
            phx-value-day={adjacent_day(@projection, 1)}
            disabled={@open_form != nil || adjacent_day(@projection, 1) == nil}
            aria-label={gettext("Next day")}
          ><.icon name="hero-chevron-right" class="h-4 w-4" /></button>
        </div>
        <div class="activity-map-day-heading">
          <span class="activity-map-day-dot" style={"background: #{@projection.color}"}></span>
          <h2>{day_label(@trip, @projection.day)}</h2>
        </div>
        <div class="activity-map-activities" data-map-activities>
          <p
            :if={@projection.activities == []}
            class="px-4 py-8 text-sm text-zinc-500 dark:text-zinc-400"
          >
            {gettext("No activities planned for this day.")}
          </p>
          <div :if={@projection.hotel_start} data-map-hotel-endpoint="start">
            <.hotel_endpoint hotel={@projection.hotel_start.hotel} />
            <.route_leg
              leg={@projection.hotel_start.leg}
              editable={@can_edit && !@editing}
              target={@myself}
            />
          </div>
          <div :for={{activity, index} <- Enum.with_index(@projection.activities)}>
            <article
              id={"map-activity-#{activity.id}"}
              data-map-activity={activity.id}
              class={[
                "activity-map-card",
                @can_edit && "is-editable",
                @selected == "activity-#{activity.id}" && "is-selected"
              ]}
              style={"--day-color: #{@projection.color}"}
            >
              <button
                type="button"
                class="activity-map-card-main"
                phx-click="map_select"
                phx-target={@myself}
                phx-value-id={"activity-#{activity.id}"}
                aria-pressed={to_string(@selected == "activity-#{activity.id}")}
                disabled={@open_form != nil}
              >
                <span class="activity-map-stop">{index + 1}</span>
                <span class="min-w-0">
                  <strong>{activity.name}</strong>
                  <span
                    :if={activity.location && activity.location.address}
                    class="activity-map-address"
                  >{activity.location.address}</span>
                  <span :if={activity.expense} class="activity-map-address"><.money_display
                    money={activity.expense.price}
                    display_currency={@display_currency}
                  /></span>
                  <span :if={!located?(activity)} class="activity-map-address">{gettext("No map pin")}</span>
                </span>
              </button>
              <span
                :if={@can_edit && length(@projection.activities) > 1}
                class="activity-map-order-actions"
              >
                <button
                  :if={index > 0}
                  type="button"
                  phx-click="map_reorder"
                  phx-target={@myself}
                  phx-value-id={activity.id}
                  phx-value-direction="up"
                  disabled={@editing}
                  aria-label={gettext("Move activity up")}
                  title={gettext("Move activity up")}
                ><.icon name="hero-play-solid" class="h-3 w-3 -rotate-90" /></button>
                <button
                  :if={index < length(@projection.activities) - 1}
                  type="button"
                  phx-click="map_reorder"
                  phx-target={@myself}
                  phx-value-id={activity.id}
                  phx-value-direction="down"
                  disabled={@editing}
                  aria-label={gettext("Move activity down")}
                  title={gettext("Move activity down")}
                ><.icon name="hero-play-solid" class="h-3 w-3 rotate-90" /></button>
              </span>
              <div :if={@can_edit} class="activity-map-card-actions">
                <button
                  type="button"
                  phx-click="map_edit"
                  phx-target={@myself}
                  phx-value-id={activity.id}
                  disabled={@editing}
                  aria-label={gettext("Edit activity")}
                  title={gettext("Edit activity")}
                ><.icon name="hero-pencil" class="h-4 w-4" /></button>
                <button
                  type="button"
                  phx-click="map_begin_place"
                  phx-target={@myself}
                  phx-value-id={activity.id}
                  disabled={@editing}
                  aria-label={
                    if located?(activity), do: gettext("Move pin"), else: gettext("Place on map")
                  }
                  title={
                    if located?(activity), do: gettext("Move pin"), else: gettext("Place on map")
                  }
                ><.icon name="hero-map-pin" class="h-4 w-4" /></button>
                <button
                  type="button"
                  class="activity-map-delete"
                  phx-click="map_delete"
                  phx-target={@myself}
                  phx-value-id={activity.id}
                  disabled={@editing}
                  aria-label={gettext("Delete")}
                  title={gettext("Delete")}
                  data-confirm={gettext("Delete this activity?")}
                ><.icon name="hero-trash" class="h-4 w-4" /></button>
              </div>
            </article>
            <.route_leg
              :if={index < length(@projection.activity_legs)}
              leg={Enum.at(@projection.activity_legs, index)}
              editable={@can_edit && !@editing}
              target={@myself}
            />
          </div>
          <div :if={@projection.hotel_end} data-map-hotel-endpoint="end">
            <.route_leg
              leg={@projection.hotel_end.leg}
              editable={@can_edit && !@editing}
              target={@myself}
            />
            <.hotel_endpoint hotel={@projection.hotel_end.hotel} />
          </div>
        </div>
        <button
          :if={@can_edit}
          type="button"
          class="activity-map-add"
          phx-click="map_add"
          phx-target={@myself}
          disabled={@open_form != nil}
        ><.icon name="hero-plus" class="h-5 w-5" />{gettext("Add activity")}</button>
      </aside>
      <section class="activity-map-panel" aria-label={gettext("Activity map")}>
        <div id="activity-map-view" class="activity-map-view" hidden={@editing}>
          <div class="activity-map-filters">
            <div class="activity-map-scopes" role="group" aria-label={gettext("Map display")}>
              <button
                :for={
                  {scope, label} <- [
                    {"all", gettext("All days")},
                    {"city", gettext("By city")},
                    {"day", gettext("One day")}
                  ]
                }
                type="button"
                phx-click="map_scope"
                phx-target={@myself}
                phx-value-scope={scope}
                disabled={@open_form != nil || (scope == "city" && @projection.cities == [])}
                aria-pressed={to_string(@projection.scope == scope)}
              >{label}</button>
            </div>
            <div
              :if={@projection.scope == "city"}
              id="activity-map-cities"
              class="activity-map-scopes activity-map-cities"
              role="group"
              aria-label={gettext("Map city")}
            >
              <button
                :for={city <- @projection.cities}
                type="button"
                phx-click="map_city"
                phx-target={@myself}
                phx-value-city_id={city.id}
                aria-pressed={to_string(city.id == @projection.city_id)}
                disabled={@open_form != nil}
              >{city.name}</button>
            </div>
            <button type="button" class="activity-map-fit" data-map-fit aria-label={gettext("Fit")}><.icon
              name="hero-arrows-pointing-out"
              class="h-4 w-4"
            /><span class="activity-map-fit-label">{gettext("Fit")}</span></button>
            <button
              type="button"
              data-map-expand
              data-offline-local
              aria-label={gettext("Expand map")}
            ><.icon
              name="hero-viewfinder-circle"
              class="h-4 w-4"
            /></button>
          </div>
          <div class="activity-map-surface" data-offline-local>
            <div id="activity-map-canvas" class="activity-map-canvas" phx-update="ignore"></div>
            <div
              id="activity-map-message"
              class="activity-map-message"
              phx-update="ignore"
              role="status"
            >
              {gettext("Loading map…")}
            </div>
            <div id="activity-map-placement" class="activity-map-placement" phx-update="ignore" hidden>
              <span>{gettext("Click the map to place the activity")}</span>
              <button type="button" data-map-cancel-place data-offline-local>{gettext("Cancel")}</button>
            </div>
            <div class="activity-map-legend" aria-label={gettext("Map legend")}>
              <span :for={day <- @projection.days}><i style={"background: #{@projection.colors[day]}"}></i>{gettext(
                "Day"
              )} {day + 1}</span>
              <span><.icon name="hero-building-office-2" class="h-4 w-4 text-rose-700" />{gettext(
                "Hotels"
              )}</span>
              <span :if={@projection.scope != "day"}><.icon
                name="hero-map-pin"
                class="h-4 w-4 text-slate-600 dark:text-slate-300"
              />{gettext("Stations")}</span>
            </div>
          </div>
        </div>
        <div :if={@editing} id="activity-map-editor" class="activity-map-editor">
          <.live_component
            module={ActivityForm}
            id={form_id(@open_form)}
            trip={@trip}
            activity={form_activity(@trip, @open_form)}
            currency_options={@currency_options}
            day_index={@projection.day}
            action={if @open_form.mode == "new", do: :new, else: :edit}
            can_edit={@can_edit}
            position={form_position(@projection, @open_form)}
            on_finish={fn -> send(self(), :close_form) end}
          />
        </div>
      </section>
    </div>
    """
  end

  attr :hotel, :map, required: true

  defp hotel_endpoint(assigns) do
    ~H"""
    <div class="activity-map-hotel-endpoint">
      <span class="activity-map-hotel-icon"><.icon name="hero-building-office-2" class="h-4 w-4" /></span>
      <div class="min-w-0">
        <strong>{@hotel.name}</strong>
      </div>
    </div>
    """
  end

  attr :leg, :map, required: true
  attr :editable, :boolean, required: true
  attr :target, :any, required: true

  defp route_leg(assigns) do
    ~H"""
    <div
      class={["activity-map-leg", @leg.kind == :hotel && "is-hotel-leg"]}
      data-map-leg={@leg.id}
      data-map-leg-kind={@leg.kind}
    >
      <span id={"map-leg-status-#{@leg.id}"} phx-update="ignore" data-map-leg-status>
        {gettext("Loading route…")}
      </span>
      <button
        type="button"
        class="activity-map-retry"
        data-map-retry={@leg.id}
        data-offline-local
        hidden
      >{gettext("Retry")}</button>
      <div
        class="activity-map-modes"
        role="group"
        aria-label={gettext("Travel mode")}
      >
        <button
          :for={
            {mode, label, icon} <- [
              {"walking", gettext("Walk"), "hero-user"},
              {"driving", gettext("Drive"), "hero-truck"}
            ]
          }
          type="button"
          phx-click={if @leg.kind == :hotel, do: "map_hotel_route_mode", else: "map_route_mode"}
          phx-target={@target}
          phx-value-from={@leg[:from_id]}
          phx-value-to={@leg[:to_id]}
          phx-value-hotel={@leg[:hotel_id]}
          phx-value-activity={@leg[:activity_id]}
          phx-value-direction={@leg[:direction]}
          phx-value-mode={mode}
          disabled={!@editable}
          aria-pressed={to_string(@leg.mode == mode)}
        ><.icon name={icon} class="h-3.5 w-3.5" />{label}</button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_event(event, _params, %{assigns: %{open_form: form}} = socket)
      when event in ~w(map_scope map_city map_day map_select) and not is_nil(form) do
    {:noreply, assign(socket, :error, gettext("Save or cancel the current edit first."))}
  end

  def handle_event("map_scope", %{"scope" => scope}, socket),
    do: navigate(socket, %{"scope" => scope})

  def handle_event("map_city", %{"city_id" => city}, socket),
    do: navigate(socket, %{"city_id" => city})

  def handle_event("map_day", %{"day" => day}, socket), do: navigate(socket, %{"day" => day})

  def handle_event("map_select", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.trip.activities, fn activity ->
           "activity-#{activity.id}" == id && activity.day_index in socket.assigns.projection.days
         end) do
      nil ->
        {:noreply, socket}

      activity ->
        navigate(assign(socket, :selected, id), %{"day" => to_string(activity.day_index + 1)})
    end
  end

  def handle_event("map_add", _, socket) do
    if socket.assigns.can_edit, do: send(self(), {:open_form, "new", "activity", "map-new"})
    {:noreply, socket}
  end

  def handle_event("map_edit", %{"id" => id}, socket) do
    if socket.assigns.can_edit && activity(socket, id),
      do: send(self(), {:open_form, "edit", "activity", id})

    {:noreply, socket}
  end

  def handle_event("map_begin_place", %{"id" => id}, socket) do
    if socket.assigns.can_edit && activity(socket, id) do
      {:noreply, push_event(socket, "activity-map-place", %{id: integer(id)})}
    else
      {:noreply, socket}
    end
  end

  def handle_event("map_place", %{"id" => id} = params, socket) do
    case Planning.set_activity_map_location(
           socket.assigns.trip,
           socket.assigns.current_user,
           integer(id),
           params
         ) do
      {:ok, _} ->
        {:reply, %{ok: true}, assign(socket, :error, nil)}

      {:error, _} ->
        {:reply, %{ok: false}, assign(socket, :error, gettext("Could not save this location."))}
    end
  end

  def handle_event("map_route_mode", %{"from" => from, "to" => to, "mode" => mode}, socket) do
    case Planning.set_activity_route_mode(
           socket.assigns.trip,
           socket.assigns.current_user,
           integer(from),
           integer(to),
           mode
         ) do
      {:ok, _} ->
        {:noreply, socket}

      {:error, _} ->
        {:noreply, assign(socket, :error, gettext("Could not save the travel mode."))}
    end
  end

  def handle_event(
        "map_hotel_route_mode",
        %{"hotel" => hotel, "activity" => activity, "direction" => direction, "mode" => mode},
        socket
      ) do
    case Planning.set_hotel_route_mode(
           socket.assigns.trip,
           socket.assigns.current_user,
           integer(hotel),
           integer(activity),
           direction,
           mode
         ) do
      {:ok, _} ->
        {:noreply, socket}

      {:error, _} ->
        {:noreply, assign(socket, :error, gettext("Could not save the travel mode."))}
    end
  end

  def handle_event("map_delete", %{"id" => id}, socket) do
    trip = Planning.get_trip!(socket.assigns.trip.id)

    with nil <- socket.assigns.open_form,
         true <- Planning.authorized?(:edit, trip, socket.assigns.current_user),
         activity when not is_nil(activity) <-
           Enum.find(trip.activities, &(to_string(&1.id) == id)),
         {:ok, _} <- Planning.delete_activity(activity) do
      selected = socket.assigns.selected
      selected = if selected == "activity-#{id}", do: nil, else: selected
      {:noreply, assign(socket, selected: selected, error: nil)}
    else
      {:error, _} -> {:noreply, assign(socket, :error, gettext("Failed to delete activity"))}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("map_reorder", %{"id" => id, "direction" => direction}, socket)
      when direction in ~w(up down) do
    delta = if direction == "up", do: -1, else: 1

    with nil <- socket.assigns.open_form,
         trip = Planning.get_trip!(socket.assigns.trip.id),
         activities = Planning.activities_for_day(socket.assigns.projection.day, trip.activities),
         index when is_integer(index) <- Enum.find_index(activities, &(to_string(&1.id) == id)),
         next when next >= 0 and next < length(activities) <- index + delta,
         {:ok, _} <-
           Planning.reorder_activity(
             Enum.at(activities, index),
             next,
             trip,
             socket.assigns.current_user
           ) do
      {:noreply, assign(socket, :error, nil)}
    else
      {:error, _} -> {:noreply, assign(socket, :error, gettext("Failed to reorder item"))}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("map_reorder", _params, socket), do: {:noreply, socket}

  defp navigate(socket, changes) do
    p = socket.assigns.projection

    params =
      Map.merge(
        %{"scope" => p.scope, "day" => to_string(p.day + 1), "city_id" => p.city_id},
        changes
      )

    send(self(), {:activity_map_navigate, params})
    {:noreply, assign(socket, :error, nil)}
  end

  defp snapshot(assigns) do
    p = assigns.projection

    %{
      pins: p.pins,
      centers: Enum.filter(p.cities, &(is_number(&1.lat) && is_number(&1.lon))),
      legs: p.legs,
      selected: assigns.selected,
      day: p.day,
      scope: p.scope,
      fit_key: p.fit_key,
      color: p.color,
      can_edit: assigns.can_edit && is_nil(assigns.open_form),
      editing: map_form?(assigns.open_form),
      locale: Gettext.get_locale(HamsterTravel.Utilities.Gettext),
      start_date: assigns.trip.start_date,
      labels: %{
        missing: gettext("Add locations to build this route"),
        loading: gettext("Loading route…"),
        failed: gettext("Route unavailable"),
        unavailable: gettext("Map is unavailable. You can continue planning in the list."),
        offline: gettext("Reconnect to load routes"),
        hotel: gettext("Hotel"),
        station: gettext("Station"),
        checkin: gettext("Check-in"),
        checkout: gettext("Checkout"),
        day: gettext("Day"),
        min: gettext("min"),
        km: gettext("km")
      }
    }
  end

  defp adjacent_day(p, delta) do
    index = Enum.find_index(p.sidebar_days, &(&1 == p.day))
    next = index + delta
    if next >= 0 && next < length(p.sidebar_days), do: Enum.at(p.sidebar_days, next) + 1
  end

  defp located?(%{location: %{lat: lat, lon: lon}}), do: is_number(lat) && is_number(lon)
  defp located?(_), do: false

  defp day_label(trip, day) do
    label = "#{gettext("Day")} #{day + 1}"

    if trip.start_date,
      do: label <> " · " <> Formatter.date_with_weekday(Date.add(trip.start_date, day)),
      else: label
  end

  defp activity(socket, id),
    do: Enum.find(socket.assigns.trip.activities, &(to_string(&1.id) == id))

  defp integer(value) do
    case Integer.parse(to_string(value)) do
      {number, ""} -> number
      _ -> 0
    end
  end

  defp map_form?(%{type: "activity"}), do: true
  defp map_form?(_), do: false
  defp form_id(form), do: "map-activity-form-#{form.id}"
  defp form_activity(_trip, %{mode: "new"}), do: nil
  defp form_activity(trip, form), do: Enum.find(trip.activities, &(to_string(&1.id) == form.id))
  defp form_position(p, %{mode: "new"}), do: length(p.activities) + 1

  defp form_position(p, form),
    do: (Enum.find_index(p.activities, &(to_string(&1.id) == form.id)) || 0) + 1
end
