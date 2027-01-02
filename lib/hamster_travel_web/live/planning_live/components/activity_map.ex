defmodule HamsterTravelWeb.Planning.ActivityMap do
  @moduledoc "Map planner with an independent day sidebar and contextual itinerary pins."
  use HamsterTravelWeb, :live_component

  import HamsterTravelWeb.Planning.PhotoComponents, only: [photo_drop_hint: 1]

  alias HamsterTravel.{Places, Planning}
  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravel.Planning.Location
  alias HamsterTravelWeb.LocationInput

  alias HamsterTravelWeb.Planning.{
    ActivityComponents,
    ActivityForm,
    ActivityPlaceDetails,
    BookmarkedPlaceForm
  }

  @impl true
  def update(%{map_search_selected: %{suggestion: suggestion}}, socket) do
    if is_nil(socket.assigns.open_form) && PlaceSuggestion.valid_point?(suggestion) do
      {:ok,
       socket
       |> assign(search_query: suggestion.name, search_selection: suggestion, error: nil)
       |> push_event("activity-map-search-result", map_suggestion(suggestion))}
    else
      {:ok, assign(socket, :error, gettext("This place has no map location."))}
    end
  end

  def update(assigns, socket) do
    socket = socket |> assign(assigns) |> assign_new(:compact, fn -> false end)
    assigns = socket.assigns

    projection =
      Planning.activity_map(assigns.trip, Map.put(assigns.params, :compact, assigns.compact))

    selected = assigns[:selected]

    selected =
      if Enum.any?(projection.activities, &("activity-#{&1.id}" == selected)), do: selected

    moving_activity_id = socket.assigns[:moving_activity_id]

    moving_activity_id =
      if assigns.can_edit && is_nil(assigns.open_form) &&
           Enum.any?(assigns.trip.activities, &(&1.id == moving_activity_id)),
         do: moving_activity_id

    options = Application.get_env(:hamster_travel, :mapbox, [])
    {bias, countries, city} = Location.context(assigns.trip, projection.day)

    {:ok,
     socket
     |> assign_new(:local_date, fn -> nil end)
     |> assign_new(:error, fn -> nil end)
     |> assign_new(:inspected_place, fn -> nil end)
     |> assign_new(:search_query, fn -> "" end)
     |> assign_new(:search_selection, fn -> nil end)
     |> assign_new(:nearby_categories, fn -> [] end)
     |> assign_new(:nearby_places, fn -> %{} end)
     |> assign_new(:show_bookmarks, fn -> false end)
     |> assign_new(:move_day_error, fn -> nil end)
     |> assign(
       moving_activity_id: moving_activity_id,
       projection: projection,
       selected: selected,
       search_bias: bias,
       search_countries: countries,
       search_city: city,
       search_available: Places.available?(),
       map_token: options[:access_token],
       map_style: options[:planning_style_url] || "mapbox://styles/mapbox/streets-v12"
     )}
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        editing: map_form?(assigns.open_form),
        moving_activity:
          Enum.find(assigns.trip.activities, &(&1.id == assigns.moving_activity_id)),
        snapshot: snapshot(assigns),
        today_day: today_day(assigns.trip, assigns.local_date),
        search_form:
          to_form(%{"query" => assigns.search_query}, as: :activity, id: "map-place-search")
      )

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
            <button
              :if={@today_day != nil}
              type="button"
              class="activity-map-today"
              phx-click="map_today"
              phx-target={@myself}
              disabled={@open_form != nil}
              aria-current={
                if @projection.scope == "day" && @projection.day == @today_day, do: "date"
              }
            >
              {gettext("Today")}
            </button>
            <button
              type="button"
              class="activity-map-icon-button activity-map-fit"
              data-map-fit
              aria-label={gettext("Fit")}
              title={gettext("Fit")}
            >
              <.icon name="hero-arrows-pointing-out" class="h-4 w-4" />
            </button>
            <button
              type="button"
              class="activity-map-icon-button"
              data-map-expand
              data-offline-local
              aria-label={gettext("Expand map")}
              title={gettext("Expand map")}
            >
              <.icon name="hero-viewfinder-circle" class="h-4 w-4" />
            </button>
            <button
              :if={@current_user}
              id="open-map-export"
              type="button"
              class="activity-map-icon-button"
              phx-click={JS.push_focus() |> JS.push("open_map_export")}
              aria-label={gettext("Export map")}
              title={gettext("Export map")}
              aria-haspopup="dialog"
              aria-controls="map-export-modal"
            >
              <.icon name="hero-arrow-down-tray" class="h-4 w-4" />
            </button>
            <div class="activity-map-bookmarks-menu">
              <button
                type="button"
                class="activity-map-bookmarks-toggle"
                phx-click="map_bookmarks_toggle"
                phx-target={@myself}
                aria-expanded={to_string(@show_bookmarks)}
                aria-label={gettext("Bookmarks")}
                title={gettext("Bookmarks")}
                disabled={@open_form != nil}
                aria-controls="map-bookmarks-list"
              >
                <.icon name="hero-bookmark" class="h-4 w-4" />
                <span>{length(@trip.bookmarked_places)}</span>
              </button>
              <div :if={@show_bookmarks} id="map-bookmarks-list" class="activity-map-bookmarks-list">
                <button
                  :if={@can_edit}
                  type="button"
                  phx-click="map_new_bookmark"
                  phx-target={@myself}
                  class="activity-map-bookmark-new"
                ><.icon name="hero-plus" class="h-4 w-4" />{gettext("Bookmark place")}</button>
                <p :if={@trip.bookmarked_places == []}>{gettext("No bookmarked places yet.")}</p>
                <div :for={place <- @trip.bookmarked_places} data-bookmark-item={place.id}>
                  <button
                    type="button"
                    phx-click="map_show_bookmark"
                    phx-value-id={place.id}
                    phx-target={@myself}
                    disabled={!located?(place)}
                    class="activity-map-bookmark-name"
                  >
                    <strong>{place.name}</strong><small>{place.location && place.location.address}</small>
                  </button>
                  <button
                    :if={@can_edit}
                    type="button"
                    phx-click="map_edit_bookmark"
                    phx-value-id={place.id}
                    phx-target={@myself}
                    aria-label={gettext("Edit bookmarked place")}
                  ><.icon name="hero-pencil" class="h-4 w-4" /></button>
                  <button
                    :if={@can_edit}
                    type="button"
                    phx-click="map_delete_bookmark"
                    phx-value-id={place.id}
                    phx-target={@myself}
                    aria-label={gettext("Remove bookmarked place")}
                    data-confirm={gettext("Remove this bookmarked place?")}
                  ><.icon name="hero-trash" class="h-4 w-4" /></button>
                </div>
              </div>
            </div>
          </div>
          <.form
            for={@search_form}
            id="map-place-search-form"
            class="activity-map-search"
            phx-change="map_search_changed"
            phx-submit="map_search_submit"
            phx-target={@myself}
          >
            <fieldset disabled={!@search_available || @editing}>
              <.icon name="hero-magnifying-glass" class="activity-map-search-icon h-4 w-4" />
              <.live_component
                module={LocationInput}
                id="map-place-search-input"
                field={@search_form[:query]}
                mode={:place}
                label={gettext("Search places")}
                placeholder={gettext("Search places")}
                bias={@search_bias}
                country_codes={@search_countries}
                city={@search_city}
                search_enabled={!@editing}
                search_error={gettext("Place search is unavailable. Try again.")}
                on_select={fn selection -> send_update(@myself, map_search_selected: selection) end}
              />
            </fieldset>
          </.form>
          <div class="activity-map-discovery" role="group" aria-label={gettext("Show places on map")}>
            <button
              :for={category <- discovery_categories()}
              type="button"
              data-map-category={category.key}
              phx-click="map_category"
              phx-target={@myself}
              phx-value-category={category.key}
              aria-pressed={to_string(category.key in @nearby_categories)}
              disabled={!@search_available || @editing}
              style={"--category-color: #{category.color}"}
            >
              <svg viewBox="0 0 24 24" aria-hidden="true"><path d={category.path} /></svg>
              {category.label}
            </button>
          </div>
          <div class="activity-map-surface" data-offline-local>
            <div id="activity-map-canvas" class="activity-map-canvas" phx-update="ignore"></div>
            <div
              id="activity-map-nearby-status"
              class="activity-map-nearby-status"
              phx-update="ignore"
              hidden
            >
              <span role="status" data-map-nearby-status></span>
              <button type="button" data-map-nearby-retry hidden>{gettext("Retry")}</button>
            </div>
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
          </div>
        </div>
        <div :if={@editing} id="activity-map-editor" class="activity-map-editor">
          <.live_component
            :if={@open_form.type == "activity"}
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
          <.live_component
            :if={@open_form.type == "bookmarked-place"}
            module={BookmarkedPlaceForm}
            id={"bookmark-form-#{@open_form.id}"}
            place={form_bookmark(@trip, @open_form)}
            action={if @open_form.mode == "new", do: :new, else: :edit}
            trip={@trip}
            current_user={@current_user}
            can_edit={@can_edit}
            day={@projection.day}
            on_finish={fn -> send(self(), :close_form) end}
          />
        </div>
      </section>
      <aside class="activity-map-sidebar" aria-label={gettext("Day activities")}>
        <p :if={@error} role="alert" class="mx-3 mt-3 text-sm text-red-600 dark:text-red-400">
          {@error}
        </p>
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
            <div
              data-photo-drop-type={@can_edit && !@editing && "accommodation"}
              data-photo-drop-id={@can_edit && !@editing && @projection.hotel_start.hotel.id}
            >
              <.photo_drop_hint :if={@can_edit && !@editing} />
              <.hotel_endpoint hotel={@projection.hotel_start.hotel} editing={@editing} />
              <.live_component
                :if={@can_edit}
                module={HamsterTravelWeb.Planning.PhotoUpload}
                id={"map-hotel-start-#{@projection.hotel_start.hotel.id}-photo-upload"}
                trip={@trip}
                current_user={@current_user}
                type="accommodation"
                entity_id={@projection.hotel_start.hotel.id}
                can_edit={@can_edit}
              />
            </div>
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
              data-photo-drop-type={@can_edit && !@editing && "activity"}
              data-photo-drop-id={@can_edit && !@editing && activity.id}
              class={[
                "activity-map-card",
                @can_edit && "is-editable",
                @selected == "activity-#{activity.id}" && "is-selected"
              ]}
              style={"--day-color: #{@projection.color}"}
            >
              <.photo_drop_hint :if={@can_edit && !@editing} />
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
                <span class="min-w-0 flex-1">
                  <span class="activity-map-card-title">
                    <strong>{activity.name}</strong>
                    <.money_display
                      :if={activity.expense}
                      money={activity.expense.price}
                      display_currency={@display_currency}
                      tag="span"
                      hide_zero
                      class="activity-map-price"
                    />
                  </span>
                  <span
                    :if={activity.location && activity.location.address}
                    class="activity-map-address"
                  >{activity.location.address}</span>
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
              <div
                :if={@can_edit || (!@editing && activity.location)}
                class="activity-map-card-toolbar"
              >
                <.stop_actions :if={!@editing} location={activity.location} />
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
                    :if={@trip.duration > 1}
                    type="button"
                    phx-click="map_open_move_day"
                    phx-target={@myself}
                    phx-value-id={activity.id}
                    disabled={@editing}
                    aria-label={gettext("Move to day")}
                    title={gettext("Move to day")}
                    aria-haspopup="dialog"
                    aria-controls="map-move-activity-modal"
                  ><.icon name="hero-calendar-days" class="h-4 w-4" /></button>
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
              </div>
              <.live_component
                :if={@can_edit}
                module={HamsterTravelWeb.Planning.PhotoUpload}
                id={"map-activity-#{activity.id}-photo-upload"}
                trip={@trip}
                current_user={@current_user}
                type="activity"
                entity_id={activity.id}
                can_edit={@can_edit}
              />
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
            <div
              data-photo-drop-type={@can_edit && !@editing && "accommodation"}
              data-photo-drop-id={@can_edit && !@editing && @projection.hotel_end.hotel.id}
            >
              <.photo_drop_hint :if={@can_edit && !@editing} />
              <.hotel_endpoint hotel={@projection.hotel_end.hotel} editing={@editing} />
              <.live_component
                :if={@can_edit}
                module={HamsterTravelWeb.Planning.PhotoUpload}
                id={"map-hotel-end-#{@projection.hotel_end.hotel.id}-photo-upload"}
                trip={@trip}
                current_user={@current_user}
                type="accommodation"
                entity_id={@projection.hotel_end.hotel.id}
                can_edit={@can_edit}
              />
            </div>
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
      <div :if={@can_edit && @moving_activity} class="fixed inset-0 z-50" data-map-day-picker>
        <ActivityComponents.move_day_dialog
          id="map-move-activity-modal"
          activity={@moving_activity}
          trip={@trip}
          error={@move_day_error}
          on_cancel={JS.push("map_close_move_day", target: @myself)}
          on_move={
            fn day -> JS.push("map_move_day", target: @myself, value: %{day: to_string(day)}) end
          }
        />
      </div>
    </div>
    """
  end

  attr :hotel, :map, required: true
  attr :editing, :boolean, required: true

  defp hotel_endpoint(assigns) do
    ~H"""
    <div class="activity-map-hotel-endpoint">
      <span class="activity-map-hotel-icon"><.icon name="hero-building-office-2" class="h-4 w-4" /></span>
      <div class="min-w-0">
        <strong>{@hotel.name}</strong>
        <span :if={@hotel.location && @hotel.location.address} class="activity-map-address">
          {@hotel.location.address}
        </span>
        <.stop_actions :if={!@editing} location={@hotel.location} />
      </div>
    </div>
    """
  end

  attr :location, :any, required: true

  defp stop_actions(assigns) do
    address = assigns.location && assigns.location.address
    address = if is_binary(address), do: String.trim(address)

    destination =
      if located?(%{location: assigns.location}),
        do: "#{assigns.location.lat},#{assigns.location.lon}",
        else: address

    assigns = assign(assigns, address: address, destination: destination)

    ~H"""
    <div :if={@destination && @destination != ""} class="activity-map-stop-actions" data-offline-local>
      <a
        href={transit_url(@destination)}
        target="_blank"
        rel="noopener noreferrer"
        aria-label={gettext("Transit in Google Maps")}
        title={gettext("Transit in Google Maps")}
      >
        <.icon name="hero-map" class="activity-map-stop-action-icon size-4" />
        <span class="activity-map-stop-action-label">{gettext("Transit in Google Maps")}</span>
      </a>
      <button
        :if={@address && @address != ""}
        type="button"
        data-copy-map-address={@address}
        aria-label={gettext("Copy address")}
        title={gettext("Copy address")}
      >
        <.icon name="hero-clipboard-document" class="activity-map-stop-action-icon size-4" />
        <span class="activity-map-stop-action-label">{gettext("Copy address")}</span>
      </button>
    </div>
    """
  end

  defp transit_url(destination) do
    "https://www.google.com/maps/dir/?" <>
      URI.encode_query(api: 1, destination: destination, travelmode: "transit")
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
      when event in ~w(map_scope map_city map_day map_today map_select) and not is_nil(form) do
    {:noreply, assign(socket, :error, gettext("Save or cancel the current edit first."))}
  end

  def handle_event(
        "map_viewport",
        %{"compact" => compact},
        %{assigns: %{compact: compact}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("map_viewport", %{"compact" => compact}, socket) when is_boolean(compact) do
    {:ok, socket} = update(%{compact: compact}, socket)
    {:noreply, socket}
  end

  def handle_event("map_local_date", %{"date" => value}, socket) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:noreply, assign(socket, :local_date, date)}
      {:error, _reason} -> {:noreply, socket}
    end
  end

  def handle_event("map_today", _params, socket) do
    %{trip: trip, local_date: date, projection: projection} = socket.assigns

    case today_day(trip, date) do
      nil -> {:noreply, socket}
      day when projection.scope == "day" and projection.day == day -> {:noreply, socket}
      day -> navigate(socket, %{"scope" => "day", "day" => to_string(day + 1)})
    end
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

      %{day_index: day} when day == socket.assigns.projection.day ->
        {:noreply, assign(socket, selected: id, error: nil)}

      activity ->
        navigate(assign(socket, :selected, id), %{"day" => to_string(activity.day_index + 1)})
    end
  end

  def handle_event("map_add", _, socket) do
    if socket.assigns.can_edit, do: send(self(), {:open_form, "new", "activity", "map-new"})
    {:noreply, socket}
  end

  def handle_event("map_search_changed", %{"activity" => %{"query" => query}}, socket) do
    {:noreply, assign(socket, :search_query, query)}
  end

  def handle_event("map_search_submit", _, socket), do: {:noreply, socket}

  def handle_event("map_bookmarks_toggle", _, socket),
    do: {:noreply, assign(socket, :show_bookmarks, !socket.assigns.show_bookmarks)}

  def handle_event("map_new_bookmark", _, socket) do
    if socket.assigns.can_edit && is_nil(socket.assigns.open_form),
      do: send(self(), {:open_form, "new", "bookmarked-place", "bookmark-new"})

    {:noreply, assign(socket, :show_bookmarks, false)}
  end

  def handle_event("map_show_bookmark", %{"id" => id}, socket) do
    if bookmark(socket, id) do
      {:noreply,
       socket
       |> assign(:show_bookmarks, false)
       |> push_event("activity-map-show-bookmark", %{id: "bookmark-#{id}"})}
    else
      {:noreply, socket}
    end
  end

  def handle_event("map_edit_bookmark", %{"id" => id}, socket) do
    if socket.assigns.can_edit && is_nil(socket.assigns.open_form) && bookmark(socket, id),
      do: send(self(), {:open_form, "edit", "bookmarked-place", id})

    {:noreply, assign(socket, :show_bookmarks, false)}
  end

  def handle_event("map_delete_bookmark", %{"id" => id}, socket) do
    result =
      if is_nil(socket.assigns.open_form),
        do:
          Planning.delete_bookmarked_place(
            socket.assigns.trip,
            socket.assigns.current_user,
            integer(id)
          )

    case result do
      {:ok, _} -> {:noreply, socket}
      _ -> {:noreply, assign(socket, :error, gettext("Could not remove this bookmarked place."))}
    end
  end

  def handle_event("map_bookmark_place", %{"request" => request}, socket) do
    with nil <- socket.assigns.open_form,
         %{request: ^request, params: place} <- socket.assigns.inspected_place,
         {:ok, bookmark} <-
           Planning.bookmark_place_from_map(
             socket.assigns.trip,
             socket.assigns.current_user,
             place
           ) do
      {:reply, %{ok: true, id: "bookmark-#{bookmark.id}"}, assign(socket, :error, nil)}
    else
      _ ->
        {:reply, %{ok: false}, assign(socket, :error, gettext("Could not bookmark this place."))}
    end
  end

  def handle_event("map_category", %{"category" => key}, socket) do
    categories = socket.assigns.nearby_categories

    if is_nil(socket.assigns.open_form) && Enum.any?(discovery_categories(), &(&1.key == key)) do
      categories =
        if key in categories, do: List.delete(categories, key), else: categories ++ [key]

      {:noreply,
       socket
       |> cancel_async(:nearby_places)
       |> assign(nearby_categories: categories, nearby_places: %{})}
    else
      {:noreply, socket}
    end
  end

  def handle_event("map_nearby", %{"request" => request, "bounds" => bounds}, socket)
      when is_integer(request) and is_map(bounds) do
    categories = socket.assigns.nearby_categories
    language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    bounds = %{
      west: bounds["west"],
      south: bounds["south"],
      east: bounds["east"],
      north: bounds["north"]
    }

    if categories != [] && is_nil(socket.assigns.open_form) do
      {:reply, %{ok: true},
       socket
       |> cancel_async(:nearby_places)
       |> assign(:nearby_request, request)
       |> start_async(:nearby_places, fn ->
         {request, Places.nearby_places(categories, bounds, language: language)}
       end)}
    else
      {:reply, %{ok: false}, socket}
    end
  end

  def handle_event("map_nearby", _, socket), do: {:reply, %{ok: false}, socket}

  def handle_event("map_add_place", params, socket) do
    with nil <- socket.assigns.open_form,
         %{request: request, params: place} <- socket.assigns.inspected_place,
         true <- params["request"] == request,
         {:ok, activity} <-
           Planning.add_activity_from_map(
             socket.assigns.trip,
             socket.assigns.current_user,
             socket.assigns.projection.day,
             place
           ) do
      {:reply, %{ok: true}, assign(socket, selected: "activity-#{activity.id}", error: nil)}
    else
      _ -> {:reply, %{ok: false}, assign(socket, :error, gettext("Could not add this place."))}
    end
  end

  def handle_event("map_inspect_place", %{"request" => request, "name" => name} = params, socket)
      when is_integer(request) and is_binary(name) and byte_size(name) in 1..1024 do
    suggestion = selected_map_suggestion(socket, params["selection"])

    selected? = suggestion != nil

    params =
      if selected? do
        %{
          "name" => suggestion.name,
          "lat" => suggestion.lat,
          "lon" => suggestion.lon,
          "address" => suggestion.address,
          "provider_id" => suggestion.provider_id
        }
      else
        Map.take(params, ~w(name lat lon address))
      end

    place = %{name: params["name"], lat: params["lat"], lon: params["lon"]}

    if is_nil(socket.assigns.open_form) && PlaceSuggestion.valid_point?(place) do
      language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

      {:reply, %{ok: true},
       socket
       |> cancel_async(:map_place_details)
       |> assign(:inspected_place, nil)
       |> assign(:pending_place, %{
         request: request,
         params: params
       })
       |> start_async(:map_place_details, fn ->
         result =
           if selected?,
             do: Places.place_details(suggestion, language: language),
             else: Places.map_place_details(place, language: language)

         {request, params, result}
       end)}
    else
      {:reply, %{ok: false}, socket}
    end
  end

  def handle_event("map_inspect_place", _, socket), do: {:reply, %{ok: false}, socket}

  def handle_event("map_edit", %{"id" => id}, socket) do
    if socket.assigns.can_edit && activity(socket, id),
      do: send(self(), {:open_form, "edit", "activity", id})

    {:noreply, socket}
  end

  def handle_event("map_open_move_day", %{"id" => id}, socket) do
    case activity(socket, id) do
      %{id: activity_id} when socket.assigns.can_edit and is_nil(socket.assigns.open_form) ->
        {:noreply, assign(socket, moving_activity_id: activity_id, move_day_error: nil)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("map_close_move_day", _, socket),
    do: {:noreply, assign(socket, moving_activity_id: nil, move_day_error: nil)}

  def handle_event("map_move_day", %{"day" => value}, socket) when is_binary(value) do
    with true <- socket.assigns.can_edit && is_nil(socket.assigns.open_form),
         id when is_integer(id) <- socket.assigns.moving_activity_id,
         {day, ""} <- Integer.parse(value),
         trip = Planning.get_trip!(socket.assigns.trip.id),
         activity when not is_nil(activity) <- Enum.find(trip.activities, &(&1.id == id)),
         true <- day != activity.day_index,
         {:ok, _} <-
           Planning.move_activity_to_day(activity, day, trip, socket.assigns.current_user) do
      {:noreply, assign(socket, moving_activity_id: nil, move_day_error: nil, selected: nil)}
    else
      _ -> {:noreply, assign(socket, :move_day_error, gettext("Could not move this activity."))}
    end
  end

  def handle_event("map_move_day", _, socket), do: {:noreply, socket}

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

  @impl true
  def handle_async(:nearby_places, {:ok, {request, result}}, socket) do
    places =
      case result do
        {:ok, places} -> Enum.filter(places, &PlaceSuggestion.valid_point?/1)
        _ -> []
      end

    {:noreply,
     socket
     |> assign(:nearby_places, Map.new(places, &{PlaceSuggestion.key(&1), &1}))
     |> push_event("activity-map-nearby", %{
       request: request,
       places:
         Enum.map(places, fn place ->
           place
           |> map_suggestion()
           |> Map.put(
             :group,
             Places.nearby_category(place.category, socket.assigns.nearby_categories)
           )
         end),
       limit: Places.nearby_limit(),
       error: !match?({:ok, _}, result)
     })}
  end

  def handle_async(:nearby_places, {:exit, _}, socket),
    do:
      handle_async(
        :nearby_places,
        {:ok, {socket.assigns.nearby_request, {:error, :provider_error}}},
        socket
      )

  def handle_async(:map_place_details, {:ok, {request, place, result}}, socket) do
    {place, info} =
      case result do
        {:ok, details} ->
          place =
            Map.merge(place, %{
              "address" => details.address || place["address"],
              "provider_id" => details.provider_id || place["provider_id"],
              "link" => details.website,
              "description" => ActivityPlaceDetails.description(details),
              "bookmark_description" => ActivityPlaceDetails.bookmark_description(details)
            })

          hours =
            if details.opening_hours,
              do: ActivityPlaceDetails.opening_hours(details.opening_hours)

          {place, %{website: details.website, hours: hours}}

        _ ->
          {place, %{unavailable: true}}
      end

    {:noreply,
     socket
     |> assign(:inspected_place, %{request: request, params: place})
     |> push_event(
       "activity-map-place-details",
       Map.merge(info, %{
         request: request,
         address: place["address"]
       })
     )}
  end

  def handle_async(:map_place_details, {:exit, _}, socket) do
    pending = socket.assigns.pending_place

    handle_async(
      :map_place_details,
      {:ok, {pending.request, pending.params, {:error, :provider_error}}},
      socket
    )
  end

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
      pins: Enum.map(p.pins, &Map.put(&1, :transit_url, transit_url("#{&1.lat},#{&1.lon}"))),
      centers: Enum.filter(p.cities, &(is_number(&1.lat) && is_number(&1.lon))),
      legs: p.legs,
      selected: assigns.selected,
      day: p.day,
      scope: p.scope,
      fit_key: p.fit_key,
      color: p.color,
      can_edit:
        assigns.can_edit && is_nil(assigns.open_form) && is_nil(assigns.moving_activity_id),
      editing: map_form?(assigns.open_form) || assigns.moving_activity_id != nil,
      nearby_categories: assigns.nearby_categories,
      nearby_available: assigns.search_available,
      discovery_categories: discovery_categories(),
      locale: Gettext.get_locale(HamsterTravel.Utilities.Gettext),
      start_date: assigns.trip.start_date,
      labels: %{
        missing: gettext("Add locations to build this route"),
        loading: gettext("Loading route…"),
        failed: gettext("Route unavailable"),
        unavailable: gettext("Map is unavailable. You can continue planning in the list."),
        offline: gettext("Reconnect to load routes"),
        copy_address: gettext("Copy address"),
        address_copied: gettext("Address copied"),
        copy_failed: gettext("Could not copy address"),
        transit: gettext("Transit in Google Maps"),
        hotel: gettext("Hotel"),
        station: gettext("Station"),
        bookmark: gettext("Bookmarked place"),
        bookmark_place: gettext("Bookmark place"),
        edit_bookmark: gettext("Edit bookmarked place"),
        remove_bookmark: gettext("Remove bookmarked place"),
        remove_bookmark_confirm: gettext("Remove this bookmarked place?"),
        checkin: gettext("Check-in"),
        checkout: gettext("Checkout"),
        day: gettext("Day"),
        min: gettext("min"),
        km: gettext("km"),
        add_place: gettext("Add to day %{day}", day: p.day + 1),
        add_place_short: gettext("Add"),
        details_loading: gettext("Loading place details…"),
        details_unavailable: gettext("Place details unavailable"),
        nearby_loading: gettext("Finding places…"),
        nearby_empty: gettext("No places found in this area."),
        nearby_failed: gettext("Could not load places."),
        nearby_zoom: gettext("Zoom in to find places."),
        nearby_offline: gettext("Reconnect to find places."),
        nearby_places: gettext("Nearby places"),
        nearby_cluster: gettext("%{count} places. Zoom in.", count: "{count}"),
        nearby_limit:
          gettext("Showing up to %{count} places. Zoom in for more.",
            count: Places.nearby_limit()
          ),
        categories: %{
          "museum" => gettext("Museum"),
          "park" => gettext("Park"),
          "restaurant" => gettext("Restaurant"),
          "cafe" => gettext("Cafe"),
          "attraction" => gettext("Attraction"),
          "historic" => gettext("Historic site"),
          "viewpoint" => gettext("Viewpoint"),
          "shop" => gettext("Shop")
        }
      }
    }
  end

  defp selected_map_suggestion(socket, key) do
    search = socket.assigns.search_selection

    Map.get(socket.assigns.nearby_places, key) ||
      if(search && key == PlaceSuggestion.key(search), do: search)
  end

  defp map_suggestion(suggestion) do
    %{
      name: suggestion.name,
      lat: suggestion.lat,
      lon: suggestion.lon,
      address: suggestion.address,
      category: suggestion.category,
      group: Places.nearby_category(suggestion.category),
      selection: PlaceSuggestion.key(suggestion)
    }
  end

  defp discovery_categories do
    [
      %{
        key: "restaurants",
        label: gettext("Restaurants"),
        color: "#b45309",
        path: "M5 3v6m4-6v6M3 3v5a4 4 0 0 0 8 0V3M7 12v9M20 3c-4 2-5 7-5 10h5m0-10v18"
      },
      %{
        key: "cafes",
        label: gettext("Cafés"),
        color: "#92400e",
        path: "M4 8h13v6a6.5 6.5 0 0 1-13 0V8Zm13 1h2a3 3 0 0 1 0 6h-2M3 21h16M7 3v2m5-2v2"
      },
      %{
        key: "groceries",
        label: gettext("Groceries"),
        color: "#15803d",
        path:
          "M3 3h2l3 12h10l3-9H6M9 21a1 1 0 1 0 0-2 1 1 0 0 0 0 2Zm9 0a1 1 0 1 0 0-2 1 1 0 0 0 0 2Z"
      },
      %{
        key: "sights",
        label: gettext("Sights"),
        color: "#0369a1",
        path: "M3 7h4l2-3h6l2 3h4v14H3V7Zm9 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8Z"
      },
      %{
        key: "museums",
        label: gettext("Museums"),
        color: "#7e22ce",
        path: "m3 8 9-5 9 5H3Zm0 13h18M5 11v7m5-7v7m4-7v7m5-7v7"
      },
      %{
        key: "parks",
        label: gettext("Parks"),
        color: "#047857",
        path: "m12 2-6 7h3l-5 7h6v6h4v-6h6l-5-7h3l-6-7Z"
      },
      %{
        key: "bars",
        label: gettext("Bars"),
        color: "#be185d",
        path: "m3 3 9 10 9-10H3Zm9 10v8m-5 0h10M7 7h10"
      }
    ]
  end

  defp today_day(%{start_date: %Date{} = start_date, duration: duration}, %Date{} = date) do
    day = Date.diff(date, start_date)
    if day >= 0 && day < duration, do: day
  end

  defp today_day(_trip, _date), do: nil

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

  defp bookmark(socket, id),
    do: Enum.find(socket.assigns.trip.bookmarked_places, &(to_string(&1.id) == id))

  defp form_bookmark(trip, %{mode: "new"}),
    do: %Planning.BookmarkedPlace{trip_id: trip.id, location: nil}

  defp form_bookmark(trip, form),
    do: Enum.find(trip.bookmarked_places, &(to_string(&1.id) == form.id))

  defp integer(value) do
    case Integer.parse(to_string(value)) do
      {number, ""} -> number
      _ -> 0
    end
  end

  defp map_form?(%{type: "activity"}), do: true
  defp map_form?(%{type: "bookmarked-place"}), do: true
  defp map_form?(_), do: false
  defp form_id(form), do: "map-activity-form-#{form.id}"
  defp form_activity(_trip, %{mode: "new"}), do: nil
  defp form_activity(trip, form), do: Enum.find(trip.activities, &(to_string(&1.id) == form.id))
  defp form_position(p, %{mode: "new"}), do: length(p.activities) + 1

  defp form_position(p, form),
    do: (Enum.find_index(p.activities, &(to_string(&1.id) == form.id)) || 0) + 1
end
