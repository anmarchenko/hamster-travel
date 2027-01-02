defmodule HamsterTravelWeb.Planning.ShowTrip do
  @moduledoc """
  Trip page
  """
  use HamsterTravelWeb, :live_view

  use LiveStash,
    adapter: LiveStash.Adapters.BrowserMemory,
    security_mode: :encrypt,
    stored_keys: [:open_form]

  require Logger

  import HamsterTravelWeb.Planning.FinancialReport
  import HamsterTravelWeb.Planning.PlanningComponents
  import HamsterTravelWeb.Icons.Airplane

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.Trip
  alias HamsterTravel.Social
  alias HamsterTravel.Utilities.PhotoUpload
  alias HamsterTravelWeb.Cldr
  alias HamsterTravelWeb.CoreComponents
  alias HamsterTravelWeb.Planning.ShowTripTabs
  alias HamsterTravelWeb.TripPdf

  alias HamsterTravelWeb.Planning.{
    Accommodation,
    AccommodationNew,
    Activity,
    ActivityNew,
    BudgetCategory,
    BudgetCategoryNew,
    BudgetExpense,
    DayExpense,
    DayExpenseNew,
    Destination,
    DestinationNew,
    Note,
    NoteNew,
    Transfer,
    TransferNew
  }

  @tabs ["itinerary", "activities", "budget", "notes"]
  @destination_tabs ["itinerary", "activities"]
  @open_form_types ~w(destination accommodation transfer activity bookmarked-place day-expense note budget-category budget-expense)
  @budget_expense_sources ~w(hotel transfer activity)
  @drag_drop_edit_events ~w(move_transfer move_activity reorder_activity reorder_note)
  @day_move_types [:destinations, :accommodations, :transfers, :activities, :day_expenses]

  @impl true
  def render(assigns) do
    ~H"""
    <.container
      id="trip-offline-header"
      full
      nomargin
      data-offline-lock
      class="px-6 pt-2 pb-2 sm:mt-4 sm:p-6 3xl:max-w-[1920px]"
    >
      <div class="flex flex-col-reverse sm:flex-row">
        <div class="min-w-0 flex-1 flex flex-col gap-y-4">
          <.header class="trip-heading">
            {@trip.name}
            <:subtitle>
              {Cldr.date_range(@trip.start_date, @trip.end_date)}
              <.link
                :if={@trip.status == Trip.finished() && @can_edit}
                navigate={~p"/journals/#{@trip.slug}"}
                class="flex w-fit items-center gap-1 underline underline-offset-4 sm:inline-flex"
              >
                <.icon name="hero-book-open" class="size-4" />
                {gettext("Travel journal")}
              </.link>
            </:subtitle>
            <:actions :if={@current_user}>
              <div id="trip-actions" class="trip-actions" role="group" aria-label={gettext("Actions")}>
                <.link
                  :if={@can_edit}
                  navigate={trip_url(@trip.slug, :edit, @return_to)}
                  class="trip-action"
                  aria-label={gettext("Edit")}
                  title={gettext("Edit")}
                >
                  <.icon name="hero-pencil" class="h-4 w-4" />
                </.link>
                <.link
                  navigate={trip_url(@trip.id, :copy, @return_to)}
                  class="trip-action"
                  aria-label={gettext("Make a copy")}
                  title={gettext("Make a copy")}
                >
                  <.icon name="hero-document-duplicate" class="h-4 w-4" />
                </.link>
                <button
                  type="button"
                  phx-click="export_pdf"
                  disabled={@pdf_export_status == :running}
                  aria-busy={to_string(@pdf_export_status == :running)}
                  aria-label={pdf_export_label(@pdf_export_status)}
                  title={pdf_export_label(@pdf_export_status)}
                  class="trip-action"
                >
                  <.icon
                    name={pdf_export_icon(@pdf_export_status)}
                    class={[
                      "h-4 w-4",
                      @pdf_export_status == :running && "animate-spin motion-reduce:animate-none"
                    ]}
                  />
                  <span class="sr-only" role="status">{if @pdf_export_status == :running,
                    do: pdf_export_label(@pdf_export_status)}</span>
                </button>
                <button
                  :if={Planning.authorized?(:delete, @trip, @current_user)}
                  type="button"
                  phx-click="delete_trip"
                  data-confirm={gettext("Are you sure you want to delete this trip?")}
                  aria-label={gettext("Delete")}
                  title={gettext("Delete")}
                  class="trip-action trip-action-delete"
                >
                  <.icon name="hero-trash" class="h-4 w-4" />
                </button>
              </div>
            </:actions>
          </.header>
          <.shorts trip={@trip} budget={@budget} display_currency={@display_currency} />
          <.inline :if={@current_user} class="items-center gap-3 flex-wrap">
            <.status_row trip={@trip} class="gap-3" />
            <.trip_participants
              participants={@trip_participants}
              removable_participant_ids={@removable_participant_ids}
              can_add_participants={@can_add_participants}
            />
          </.inline>
          <.status_row :if={!@current_user} trip={@trip} />
        </div>
        <div class="sm:pl-6">
          <div class="flex flex-col items-start gap-3 sm:items-end">
            <div :if={Planning.cover_present?(@trip.cover)} class="relative w-fit">
              <label
                for={@can_edit && @uploads.cover.ref}
                class={["block", @can_edit && "cursor-pointer", !@can_edit && "pointer-events-none"]}
              >
                <img
                  class="max-h-80 mb-4 sm:mb-0 sm:h-56 sm:w-auto sm:max-h-full shadow-lg rounded-md"
                  src={Planning.cover_url({@trip.cover, @trip}, :hero)}
                  data-cover-image
                />
              </label>
              <button
                :if={@can_edit}
                type="button"
                phx-click="remove_cover"
                data-confirm={gettext("Remove the cover image?")}
                class="absolute -right-2 -top-2 z-10 inline-flex h-8 w-8 items-center justify-center rounded-full border border-white/80 bg-white/90 text-rose-600 shadow-md transition-colors hover:bg-rose-600 hover:text-white dark:border-zinc-950/60 dark:bg-zinc-950/85 dark:text-rose-300 dark:hover:bg-rose-600 dark:hover:text-white"
                aria-label={gettext("Remove cover")}
              >
                <.icon name="hero-trash" class="h-4 w-4" />
              </button>
            </div>
            <.cover_upload
              :if={@can_edit}
              trip={@trip}
              uploads={@uploads}
              cover_upload_errors={@cover_upload_errors}
            />
          </div>
        </div>
      </div>
    </.container>

    <.container
      full
      class="mt-*! p-*! py-3 sm:py-6 px-6 sm:px-10 mb-10 mt-0 sm:mt-4 bg-white dark:bg-zinc-800 rounded-md 3xl:max-w-[1920px]"
    >
      <.planning_tabs active_tab={@active_tab} />
      <.render_tabs
        trip={@trip}
        day_projection={@day_projection}
        active_tab={@active_tab}
        budget={@budget}
        budget_report={@budget_report}
        display_currency={@display_currency}
        current_user={@current_user}
        can_edit={@can_edit}
        open_form={@open_form}
        reading_note_id={@reading_note_id}
        activity_view={@activity_view}
        activity_map_params={@activity_map_params}
        notes_path={~p"/trips/#{@trip.slug}?#{[tab: "notes", return_to: @return_to]}"}
      />
    </.container>

    <.live_component
      module={HamsterTravelWeb.Planning.PhotoGallery}
      id="trip-photo-gallery"
      trip={@trip}
      current_user={@current_user}
      can_edit={@can_edit}
    />

    <.modal
      :if={@map_export}
      id="map-export-modal"
      padding_class="px-5 pb-5 pt-14 sm:p-8"
      max_width_class="max-w-2xl"
      show
      on_cancel={JS.push("close_map_export")}
    >
      <HamsterTravelWeb.Planning.MapExportDialog.content
        export={@map_export}
        format={@map_export_format}
      />
    </.modal>

    <.modal
      :if={@show_invite_participant_modal}
      id="trip-invite-participant-modal"
      show
      on_cancel={JS.push("close_invite_participant_modal")}
    >
      <.invite_participant_modal available_participants={@available_participants} />
    </.modal>

    <.modal
      :if={@day_orders}
      id="trip-reorder-days-modal"
      show
      max_width_class="max-w-[95vw]"
      on_cancel={JS.push("close_reorder_days_modal")}
    >
      <.reorder_days_modal
        trip={@trip}
        item_types={@day_move_types}
        day_orders={@day_orders}
        error={@day_reorder_error}
      />
    </.modal>
    """
  end

  # EVENT HANDLERS

  @impl true
  def mount(%{"trip_slug" => slug} = params, _session, socket) do
    trip = Planning.fetch_trip!(slug, socket.assigns.current_user)
    display_currency = socket.assigns.current_user.default_currency || "EUR"
    active_nav = active_nav(trip)
    return_to = return_to(params, active_nav)

    socket =
      if connected?(socket) do
        Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")
        socket
      else
        socket
      end

    socket =
      socket
      |> assign(mobile_menu: :plan_tabs)
      |> assign(offline_local_tabs: true)
      |> assign(trip_slug: trip.slug)
      |> assign(
        activity_view: activity_view(params),
        activity_map_params: Map.take(params, ~w(scope city_id day))
      )
      |> assign(active_tab: fetch_tab(params))
      |> assign(active_nav: active_nav)
      |> assign(page_title: trip.name)
      |> assign(display_currency: display_currency)
      |> assign(return_to: return_to)
      |> assign(open_form: nil)
      |> assign(reading_note_id: nil)
      |> assign(cover_upload_errors: [])
      |> assign(show_invite_participant_modal: false)
      |> assign(day_orders: nil, day_reorder_error: nil)
      |> assign(day_move_types: @day_move_types)
      |> assign(map_export: nil, map_export_format: "organic-maps")
      |> assign(pdf_export_status: :idle)
      |> assign_trip_state(trip)
      |> recover_open_form()

    socket =
      allow_upload(socket, :cover,
        accept: PhotoUpload.extensions(),
        max_entries: 1,
        max_file_size: PhotoUpload.max_file_size(),
        auto_upload: true,
        progress: &handle_progress/3
      )

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _url, socket) do
    if socket.assigns.open_form &&
         (activity_view(params) != socket.assigns.activity_view ||
            (socket.assigns.activity_view == "map" &&
               Map.take(params, ~w(scope city_id day)) !=
                 Map.take(socket.assigns.activity_map_params, ~w(scope city_id day)))) do
      {:noreply,
       socket
       |> put_flash(:error, gettext("Save or cancel the current edit first."))
       |> push_patch(
         to:
           activity_view_path(
             socket,
             socket.assigns.activity_view,
             socket.assigns.activity_map_params
           )
       )}
    else
      active_tab = fetch_tab(params)
      reading_note_id = if active_tab == "notes", do: params["note"]

      socket =
        if socket.assigns.reading_note_id != reading_note_id and socket.assigns.open_form do
          close_form(socket)
        else
          socket
        end

      socket =
        socket
        |> maybe_clear_open_form_for_tab(active_tab)
        |> assign(active_tab: active_tab)
        |> assign(
          activity_view: activity_view(params),
          activity_map_params: Map.take(params, ~w(scope city_id day))
        )
        |> assign(reading_note_id: reading_note_id)
        |> assign(return_to: return_to(params, socket.assigns.active_nav))

      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({[:photo, _operation], _payload}, socket) do
    trip = %{socket.assigns.trip | photos: Planning.list_photos(socket.assigns.trip)}
    {:noreply, assign_projected_trip(socket, trip)}
  end

  def handle_info({:activity_map_navigate, params}, socket) do
    if socket.assigns.open_form do
      {:noreply, socket}
    else
      {:noreply, push_patch(socket, to: activity_view_path(socket, "map", params), replace: true)}
    end
  end

  def handle_info({[:activity_route, :updated], _payload}, socket) do
    params = Map.put(socket.assigns.activity_map_params, "refresh", System.unique_integer())
    {:noreply, assign(socket, :activity_map_params, params)}
  end

  def handle_info({[:bookmarked_place, operation], %{value: place}}, socket) do
    socket = assign_projected_trip(socket, Planning.get_trip!(socket.assigns.trip.id))

    socket =
      if operation == :deleted &&
           open_form_matches?(socket.assigns.open_form, "edit", "bookmarked-place", place.id),
         do: close_form(socket),
         else: socket

    {:noreply, socket}
  end

  @impl true
  def handle_info({[:destination, :created], %{value: created_destination}}, socket) do
    handle_entity_event(:destination, :created, created_destination, socket)
  end

  @impl true
  def handle_info({[:destination, :updated], %{value: updated_destination}}, socket) do
    handle_entity_event(:destination, :updated, updated_destination, socket)
  end

  @impl true
  def handle_info({[:destination, :deleted], %{value: deleted_destination}}, socket) do
    handle_entity_event(:destination, :deleted, deleted_destination, socket)
  end

  @impl true
  def handle_info({[:accommodation, :created], %{value: created_accommodation}}, socket) do
    handle_entity_event(:accommodation, :created, created_accommodation, socket)
  end

  @impl true
  def handle_info({[:accommodation, :updated], %{value: updated_accommodation}}, socket) do
    handle_entity_event(:accommodation, :updated, updated_accommodation, socket)
  end

  @impl true
  def handle_info({[:accommodation, :deleted], %{value: deleted_accommodation}}, socket) do
    handle_entity_event(:accommodation, :deleted, deleted_accommodation, socket)
  end

  @impl true
  def handle_info({[:transfer, :created], %{value: created_transfer}}, socket) do
    handle_entity_event(:transfer, :created, created_transfer, socket)
  end

  @impl true
  def handle_info({[:transfer, :updated], %{value: updated_transfer}}, socket) do
    handle_entity_event(:transfer, :updated, updated_transfer, socket)
  end

  @impl true
  def handle_info({[:transfer, :deleted], %{value: deleted_transfer}}, socket) do
    handle_entity_event(:transfer, :deleted, deleted_transfer, socket)
  end

  @impl true
  def handle_info({[:activity, :created], %{value: created_activity}}, socket) do
    handle_entity_event(:activity, :created, created_activity, socket)
  end

  @impl true
  def handle_info({[:activity, :updated], %{value: updated_activity}}, socket) do
    handle_entity_event(:activity, :updated, updated_activity, socket)
  end

  @impl true
  def handle_info({[:activity, :deleted], %{value: deleted_activity}}, socket) do
    handle_entity_event(:activity, :deleted, deleted_activity, socket)
  end

  @impl true
  def handle_info({[:day_expense, :created], %{value: created_day_expense}}, socket) do
    handle_entity_event(:day_expense, :created, created_day_expense, socket)
  end

  @impl true
  def handle_info({[:day_expense, :updated], %{value: updated_day_expense}}, socket) do
    handle_entity_event(:day_expense, :updated, updated_day_expense, socket)
  end

  @impl true
  def handle_info({[:day_expense, :deleted], %{value: deleted_day_expense}}, socket) do
    handle_entity_event(:day_expense, :deleted, deleted_day_expense, socket)
  end

  @impl true
  def handle_info({[:note, event], _payload}, socket)
      when event in [:created, :updated, :deleted] do
    trip = socket.assigns.trip
    {:noreply, assign(socket, trip: %{trip | notes: Planning.list_notes(trip)})}
  end

  @impl true
  def handle_info({[:expense, :created], %{value: _created_expense}}, socket) do
    handle_expense_event(socket)
  end

  @impl true
  def handle_info({[:expense, :updated], %{value: _updated_expense}}, socket) do
    handle_expense_event(socket)
  end

  @impl true
  def handle_info({[:expense, :deleted], %{value: _deleted_expense}}, socket) do
    handle_expense_event(socket)
  end

  @impl true
  def handle_info({[:budget_category, _operation], %{value: _category}}, socket) do
    handle_budget_category_event(socket)
  end

  @impl true
  def handle_info({[:budget_category_actual_expense, _operation], %{value: _expense}}, socket) do
    handle_budget_category_event(socket)
  end

  @impl true
  def handle_info({[:trip, :updated], %{value: updated_trip}}, socket) do
    {:noreply, assign_trip_state(socket, updated_trip)}
  end

  @impl true
  def handle_info({:start_adding, component_type, component_id}, socket) do
    {:noreply, open_form(socket, "new", component_type, component_id)}
  end

  @impl true
  def handle_info({:finish_adding, _component_type}, socket) do
    {:noreply, close_form(socket)}
  end

  @impl true
  def handle_info({:open_form, mode, component_type, component_id}, socket) do
    {:noreply, open_form(socket, mode, component_type, component_id)}
  end

  @impl true
  def handle_info({:open_form, "edit", "budget-expense", source, component_id}, socket) do
    {:noreply, open_form(socket, "edit", "budget-expense", "#{source}:#{component_id}")}
  end

  @impl true
  def handle_info({:open_form, mode, component_type, entity_id, component_id}, socket) do
    {:noreply,
     open_form(socket, mode, component_type, entity_id, %{component_id: to_string(component_id)})}
  end

  @impl true
  def handle_info({:photo_upload_error, message}, socket) do
    {:noreply, put_flash(socket, :error, message)}
  end

  @impl true
  def handle_info(:close_form, socket) do
    {:noreply, close_form(socket)}
  end

  @impl true
  def handle_info(:clear_form_stash, socket) do
    {:noreply, LiveStash.reset_stash(socket)}
  end

  @impl true
  def handle_async(:trip_pdf_export, {:ok, {:ok, filename, pdf_binary}}, socket) do
    socket =
      socket
      |> assign(pdf_export_status: :idle)
      |> push_event("download-pdf", %{
        filename: filename,
        content_type: "application/pdf",
        data: Base.encode64(pdf_binary)
      })

    {:noreply, socket}
  end

  @impl true
  def handle_async(:trip_pdf_export, {:ok, {:error, reason}}, socket) do
    Logger.error(
      "Trip PDF async export failed for trip=#{socket.assigns.trip.id}: #{inspect(reason)}"
    )

    socket =
      socket
      |> assign(pdf_export_status: :idle)
      |> put_flash(:error, gettext("Failed to export trip to PDF."))

    {:noreply, socket}
  end

  @impl true
  def handle_async(:trip_pdf_export, {:exit, reason}, socket) do
    Logger.error(
      "Trip PDF async export exited for trip=#{socket.assigns.trip.id}: #{inspect(reason)}"
    )

    socket =
      socket
      |> assign(pdf_export_status: :idle)
      |> put_flash(:error, gettext("Failed to export trip to PDF."))

    {:noreply, socket}
  end

  def handle_progress(:cover, entry, socket) do
    %{trip: trip, can_edit: can_edit, uploads: uploads} = socket.assigns
    entry_errors = upload_errors(uploads.cover, entry)

    cond do
      entry_errors != [] ->
        {:noreply,
         socket
         |> cancel_upload(:cover, entry.ref)
         |> assign(cover_upload_errors: Enum.uniq(entry_errors))}

      can_edit && entry.done? ->
        result =
          consume_uploaded_entry(socket, entry, fn %{path: path} ->
            upload = %Plug.Upload{
              path: path,
              filename: entry.client_name,
              content_type: entry.client_type
            }

            {:ok, Planning.update_trip_cover(trip, upload)}
          end)

        socket =
          case result do
            {:ok, updated_trip} ->
              socket
              |> assign_trip_state(updated_trip)
              |> assign(cover_upload_errors: [])

            {:error, reason} ->
              Logger.error("Failed to store cover for trip=#{trip.id}: #{inspect(reason)}")

              socket
              |> assign(cover_upload_errors: [:upload_failed])
              |> put_flash(:error, gettext("Failed to update cover."))
          end

        {:noreply, socket}

      true ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("activity_view", %{"view" => view}, socket) when view in ["list", "map"] do
    if socket.assigns.open_form do
      {:noreply, put_flash(socket, :error, gettext("Save or cancel the current edit first."))}
    else
      params = socket.assigns.activity_map_params
      params = if view == "map", do: Map.put(params, "scope", "all"), else: params
      {:noreply, push_patch(socket, to: activity_view_path(socket, view, params))}
    end
  end

  @impl true
  def handle_event("show_trip_tab", %{"tab" => tab}, socket) when tab in @tabs do
    socket =
      socket
      |> maybe_clear_open_form_for_tab(tab)
      |> assign(:active_tab, tab)
      |> push_patch(to: trip_tab_path(socket, tab), replace: true)

    {:noreply, socket}
  end

  @impl true
  def handle_event("delete_outside_itinerary", _params, socket) do
    if socket.assigns.can_edit do
      trip = socket.assigns.trip

      trip
      |> destinations_outside()
      |> Enum.each(&Planning.delete_destination/1)

      trip
      |> accommodations_outside()
      |> Enum.each(&Planning.delete_accommodation/1)

      trip
      |> transfers_outside()
      |> Enum.each(&Planning.delete_transfer/1)

      {:noreply, socket}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("delete_outside_activities", _params, socket) do
    if socket.assigns.can_edit do
      trip = socket.assigns.trip

      trip
      |> destinations_outside()
      |> Enum.each(&Planning.delete_destination/1)

      trip
      |> activities_outside()
      |> Enum.each(&Planning.delete_activity/1)

      {:noreply, socket}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("delete_trip", _params, socket) do
    %{trip: trip, current_user: user} = socket.assigns

    socket =
      if Planning.authorized?(:delete, trip, user) do
        case Planning.delete_trip(trip) do
          {:ok, _trip} ->
            push_navigate(socket, to: socket.assigns.return_to)

          {:error, _reason} ->
            put_flash(socket, :error, gettext("Failed to delete trip."))
        end
      else
        socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("open_map_export", _params, socket) do
    {:noreply, assign(socket, map_export: Planning.map_export(socket.assigns.trip))}
  end

  def handle_event("close_map_export", _params, socket) do
    {:noreply, assign(socket, map_export: nil)}
  end

  def handle_event("map_export_format", %{"format" => format}, socket)
      when format in ~w(organic-maps google-maps) do
    {:noreply, assign(socket, map_export_format: format)}
  end

  def handle_event("export_pdf", _params, socket) do
    if socket.assigns.pdf_export_status == :running do
      {:noreply, socket}
    else
      %{
        current_user: current_user,
        display_currency: display_currency,
        trip: trip
      } = socket.assigns

      locale = current_user.locale || "en"

      socket =
        socket
        |> assign(pdf_export_status: :running)
        |> start_async(:trip_pdf_export, fn ->
          render_trip_pdf(trip, display_currency, locale)
        end)

      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("validate_cover", _params, socket) do
    upload = socket.assigns.uploads.cover
    config_errors = upload_errors(upload)

    {socket, entry_errors} =
      Enum.reduce(upload.entries, {socket, []}, fn entry, {socket, errors} ->
        entry_errors = upload_errors(upload, entry)

        if entry_errors == [] do
          {socket, errors}
        else
          {cancel_upload(socket, :cover, entry.ref), errors ++ entry_errors}
        end
      end)

    errors = Enum.uniq(config_errors ++ entry_errors)

    {:noreply, assign(socket, cover_upload_errors: errors)}
  end

  @impl true
  def handle_event("remove_cover", _params, socket) do
    %{trip: trip, can_edit: can_edit} = socket.assigns

    if can_edit do
      socket =
        case Planning.update_trip(trip, %{cover: nil}) do
          {:ok, updated_trip} ->
            assign_trip_state(socket, updated_trip)

          {:error, _changeset} ->
            put_flash(socket, :error, gettext("Failed to remove cover."))
        end

      {:noreply, socket}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("open_invite_participant_modal", _params, socket) do
    if socket.assigns.can_edit do
      {:noreply, assign(socket, :show_invite_participant_modal, true)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("close_invite_participant_modal", _params, socket) do
    if socket.assigns.can_edit do
      {:noreply, assign(socket, :show_invite_participant_modal, false)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("open_reorder_days_modal", _params, socket) do
    if socket.assigns.can_edit do
      {:noreply, assign(socket, day_orders: %{}, day_reorder_error: nil)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("close_reorder_days_modal", _params, socket) do
    {:noreply, assign(socket, day_orders: nil, day_reorder_error: nil)}
  end

  @impl true
  def handle_event("select_day_move_types", params, socket) do
    if socket.assigns.can_edit do
      selected = List.wrap(Map.get(params, "item_types"))
      item_types = Enum.filter(@day_move_types, &(Atom.to_string(&1) in selected))
      {:noreply, assign(socket, :day_move_types, item_types)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event(
        "stage_day_move",
        %{"from_day_index" => from_day_index, "to_day_index" => to_day_index},
        socket
      ) do
    if socket.assigns.can_edit do
      {:noreply, stage_day_move(socket, from_day_index, to_day_index)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("save_day_order", _params, socket) do
    case socket.assigns do
      %{can_edit: false} ->
        {:noreply, unauthorized_edit(socket)}

      %{day_orders: orders} when is_map(orders) and map_size(orders) > 0 ->
        {:noreply, save_day_order(socket, orders)}

      _ ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("quick_add_trip_participant", %{"user_id" => participant_id}, socket)
      when participant_id in [nil, ""] do
    if socket.assigns.can_edit do
      {:noreply, put_flash(socket, :error, gettext("Please choose a friend."))}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("quick_add_trip_participant", %{"user_id" => participant_id}, socket) do
    if socket.assigns.can_edit do
      {:noreply, add_trip_participant_to_socket(socket, participant_id)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event(
        "add_trip_participant",
        %{"participant" => %{"user_id" => participant_id}},
        socket
      )
      when participant_id in [nil, ""] do
    if socket.assigns.can_edit do
      {:noreply, put_flash(socket, :error, gettext("Please choose a friend."))}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event(
        "add_trip_participant",
        %{"participant" => %{"user_id" => participant_id}},
        socket
      ) do
    if socket.assigns.can_edit do
      {:noreply, add_trip_participant_to_socket(socket, participant_id)}
    else
      {:noreply, unauthorized_edit(socket)}
    end
  end

  @impl true
  def handle_event("remove_trip_participant", %{"user_id" => participant_id}, socket) do
    %{trip: trip, current_user: current_user} = socket.assigns

    socket =
      case Planning.remove_trip_participant(trip, current_user, participant_id) do
        {:ok, updated_trip} ->
          assign_trip_state(socket, updated_trip)

        {:error, :cannot_remove_author} ->
          put_flash(socket, :error, gettext("The trip author cannot be removed."))

        {:error, :not_allowed} ->
          put_flash(socket, :error, gettext("You are not allowed to remove this participant."))

        {:error, :not_found} ->
          put_flash(socket, :error, gettext("Participant not found."))

        {:error, _reason} ->
          put_flash(socket, :error, gettext("Failed to remove participant."))
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event(event, _params, %{assigns: %{can_edit: false}} = socket)
      when event in @drag_drop_edit_events do
    {:noreply, unauthorized_edit(socket)}
  end

  @impl true
  def handle_event(
        "move_transfer",
        %{"transfer_id" => transfer_id, "new_day_index" => new_day_index},
        socket
      ) do
    transfer = find_transfer_in_trip(transfer_id, socket.assigns.trip)

    case Planning.move_transfer_to_day(
           transfer,
           new_day_index,
           socket.assigns.trip,
           socket.assigns.current_user
         ) do
      {:ok, _updated_transfer} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(socket, :error, gettext("Failed to move transfer: %{reason}", reason: reason))

        Logger.error("Failed to move transfer: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "move_activity",
        %{
          "activity_id" => activity_id,
          "new_day_index" => new_day_index,
          "position" => position
        },
        socket
      ) do
    activity = find_activity_in_trip(activity_id, socket.assigns.trip)
    new_day_index = ensure_int(new_day_index)
    position = ensure_int(position)

    case Planning.move_activity_to_day(
           activity,
           new_day_index,
           socket.assigns.trip,
           socket.assigns.current_user,
           position
         ) do
      {:ok, _updated_activity} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(socket, :error, gettext("Failed to move activity: %{reason}", reason: reason))

        Logger.error("Failed to move activity: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "reorder_activity",
        %{"activity_id" => activity_id, "position" => position},
        socket
      ) do
    activity = find_activity_in_trip(activity_id, socket.assigns.trip)
    position = ensure_int(position)

    case Planning.reorder_activity(
           activity,
           position,
           socket.assigns.trip,
           socket.assigns.current_user
         ) do
      {:ok, _updated_activity} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(
            socket,
            :error,
            gettext("Failed to reorder activity: %{reason}", reason: reason)
          )

        Logger.error("Failed to reorder activity: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "reorder_note",
        %{"note_id" => note_id, "position" => position},
        socket
      ) do
    note = find_note_in_trip(note_id, socket.assigns.trip)
    position = ensure_int(position)

    case Planning.reorder_note(note, position, socket.assigns.trip, socket.assigns.current_user) do
      {:ok, _updated_note} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(socket, :error, gettext("Failed to reorder note: %{reason}", reason: reason))

        Logger.error("Failed to reorder note: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "move_day_expense",
        %{
          "day_expense_id" => day_expense_id,
          "new_day_index" => new_day_index,
          "position" => position
        },
        socket
      ) do
    day_expense = find_day_expense_in_trip(day_expense_id, socket.assigns.trip)
    new_day_index = ensure_int(new_day_index)
    position = ensure_int(position)

    case Planning.move_day_expense_to_day(
           day_expense,
           new_day_index,
           socket.assigns.trip,
           socket.assigns.current_user,
           position
         ) do
      {:ok, _updated_day_expense} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(
            socket,
            :error,
            gettext("Failed to move expense: %{reason}", reason: reason)
          )

        Logger.error("Failed to move day expense: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "reorder_day_expense",
        %{"day_expense_id" => day_expense_id, "position" => position},
        socket
      ) do
    day_expense = find_day_expense_in_trip(day_expense_id, socket.assigns.trip)
    position = ensure_int(position)

    case Planning.reorder_day_expense(
           day_expense,
           position,
           socket.assigns.trip,
           socket.assigns.current_user
         ) do
      {:ok, _updated_day_expense} ->
        {:noreply, socket}

      {:error, reason} ->
        socket =
          put_flash(
            socket,
            :error,
            gettext("Failed to reorder expense: %{reason}", reason: reason)
          )

        Logger.error("Failed to reorder day expense: #{inspect(reason)}")

        {:noreply, socket}
    end
  end

  # COMPONENTS
  def render_tabs(assigns) do
    assigns =
      assign(
        assigns,
        :currency_options,
        Cldr.trip_currencies(assigns.trip, assigns.display_currency)
      )

    ~H"""
    <div id="trip-tab-panels">
      <section
        id="trip-tab-panel-itinerary"
        role="tabpanel"
        aria-labelledby="trip-tab-itinerary"
        data-trip-tab-panel
        data-offline-lock
        class={@active_tab != "itinerary" && "hidden"}
      >
        <.tab_itinerary
          day_projection={@day_projection}
          trip={@trip}
          currency_options={@currency_options}
          accommodations={@trip.accommodations}
          accommodations_outside={accommodations_outside(@trip)}
          destinations={@trip.destinations}
          destinations_outside={destinations_outside(@trip)}
          transfers={@trip.transfers}
          transfers_outside={transfers_outside(@trip)}
          budget={@budget}
          tab_budget={@budget_report.itinerary_budget}
          photo_count={if @active_tab == "itinerary", do: length(@trip.photos)}
          display_currency={@display_currency}
          current_user={@current_user}
          can_edit={@can_edit}
          open_form={open_form_for_tab(@open_form, "itinerary")}
        />
      </section>
      <section
        id="trip-tab-panel-activities"
        role="tabpanel"
        aria-labelledby="trip-tab-activities"
        data-trip-tab-panel
        data-offline-lock
        class={@active_tab != "activities" && "hidden"}
      >
        <div class="activity-view-selector" role="group" aria-label={gettext("Planning view")}>
          <button
            type="button"
            phx-click="activity_view"
            phx-value-view="list"
            disabled={@open_form != nil}
            aria-pressed={to_string(@activity_view != "map")}
          >
            <.icon name="hero-list-bullet" class="h-5 w-5" />{gettext("Plan as list")}
          </button>
          <button
            type="button"
            phx-click="activity_view"
            phx-value-view="map"
            disabled={@open_form != nil}
            aria-pressed={to_string(@activity_view == "map")}
          >
            <.icon name="hero-map" class="h-5 w-5" />{gettext("Plan as map")}
          </button>
        </div>
        <.tab_budget
          :if={@active_tab == "activities" && @activity_view == "map"}
          budget={@budget}
          display_currency={@display_currency}
          secondary_budget={@budget_report.activities_budget}
          secondary_label={gettext("Activities")}
          photo_count={length(@trip.photos)}
        />
        <.live_component
          :if={@active_tab == "activities" && @activity_view == "map"}
          module={HamsterTravelWeb.Planning.ActivityMap}
          id="trip-activity-map"
          trip={@trip}
          params={@activity_map_params}
          current_user={@current_user}
          can_edit={@can_edit}
          currency_options={@currency_options}
          display_currency={@display_currency}
          open_form={open_form_for_tab(@open_form, "activities")}
        />
        <.tab_activity
          :if={@active_tab != "activities" || @activity_view != "map"}
          day_projection={@day_projection}
          trip={@trip}
          currency_options={@currency_options}
          destinations={@trip.destinations}
          destinations_outside={destinations_outside(@trip)}
          activities={@trip.activities}
          activities_outside={activities_outside(@trip)}
          budget={@budget}
          tab_budget={@budget_report.activities_budget}
          photo_count={if @active_tab == "activities", do: length(@trip.photos)}
          display_currency={@display_currency}
          can_edit={@can_edit}
          open_form={open_form_for_tab(@open_form, "activities")}
          current_user={@current_user}
        />
      </section>
      <section
        id="trip-tab-panel-budget"
        role="tabpanel"
        aria-labelledby="trip-tab-budget"
        data-trip-tab-panel
        data-offline-lock
        class={@active_tab != "budget" && "hidden"}
      >
        <.tab_budget_view
          day_projection={@day_projection}
          trip={@trip}
          current_user={@current_user}
          currency_options={@currency_options}
          budget={@budget}
          budget_report={@budget_report}
          photo_count={if @active_tab == "budget", do: length(@trip.photos)}
          display_currency={@display_currency}
          can_edit={@can_edit}
          open_form={open_form_for_tab(@open_form, "budget")}
        />
      </section>
      <section
        id="trip-tab-panel-notes"
        role="tabpanel"
        aria-labelledby="trip-tab-notes"
        data-trip-tab-panel
        data-offline-lock
        class={@active_tab != "notes" && "hidden"}
      >
        <.tab_budget
          budget={@budget}
          display_currency={@display_currency}
          photo_count={if @active_tab == "notes", do: length(@trip.photos)}
        />
        <.tab_notes
          trip={@trip}
          can_edit={@can_edit}
          open_form={open_form_for_tab(@open_form, "notes")}
          reading_note_id={@reading_note_id}
          notes_path={@notes_path}
        />
      </section>
    </div>
    """
  end

  attr(:active_tab, :string, required: true)
  attr(:class, :string, default: nil)

  def planning_tabs(assigns) do
    ~H"""
    <nav
      id="trip-tabs"
      role="tablist"
      aria-label={gettext("Trip plan")}
      class={
        CoreComponents.build_class([
          "pc-tabs pc-tabs--underline hidden sm:flex",
          @class
        ])
      }
    >
      <button
        :for={tab <- ShowTripTabs.tabs()}
        id={"trip-tab-#{tab}"}
        type="button"
        role="tab"
        aria-selected={to_string(@active_tab == tab)}
        aria-controls={"trip-tab-panel-#{tab}"}
        data-trip-tab={tab}
        data-trip-tab-kind="desktop"
        data-offline-local
        phx-click={ShowTripTabs.show(tab)}
        class={desktop_tab_classes(@active_tab == tab)}
      >
        <.inline :if={tab == "itinerary"}>
          <.airplane /> {gettext("Transfers and hotels")}
        </.inline>
        <.inline :if={tab == "activities"}>
          <.icon name="hero-ticket" class="h-5 w-5" /> {gettext("Activities")}
        </.inline>
        <.inline :if={tab == "budget"}>
          <.icon name="hero-banknotes" class="h-5 w-5" /> {gettext("Budget")}
        </.inline>
        <.inline :if={tab == "notes"}>
          <.icon name="hero-document-text" class="h-5 w-5" /> {gettext("Notes")}
        </.inline>
      </button>
    </nav>
    """
  end

  attr(:trip, Trip, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:open_form, :map, default: nil)
  attr(:reading_note_id, :string, default: nil)
  attr(:notes_path, :string, required: true)

  def tab_notes(assigns) do
    assigns =
      assign(
        assigns,
        :reading_note,
        Enum.find(assigns.trip.notes, &(to_string(&1.id) == assigns.reading_note_id))
      )

    ~H"""
    <div
      id={"notes-#{@trip.id}"}
      phx-hook="ActivityDragDrop"
      data-can-edit={to_string(@can_edit)}
      data-online-notebook={@trip.notes != []}
      class={["mt-5 flex w-full flex-col gap-4", @reading_note && "max-w-3xl"]}
    >
      <.live_component
        :if={@can_edit && !@reading_note}
        module={NoteNew}
        id="note-new"
        trip={@trip}
        can_edit={@can_edit}
        edit={open_form_matches?(@open_form, "new", "note", "note-new")}
      />

      <div
        :if={@trip.notes == []}
        class="w-full max-w-3xl rounded-xl border border-dashed border-zinc-300 px-5 py-10 text-center text-sm text-zinc-500 dark:border-zinc-700 dark:text-zinc-400"
      >
        <.icon name="hero-book-open" class="mb-2 h-6 w-6" />
        <p>{gettext("No notes yet.")}</p>
      </div>

      <.live_component
        :if={@reading_note}
        module={Note}
        id={"note-#{@reading_note.id}"}
        trip={@trip}
        note={@reading_note}
        can_edit={@can_edit}
        edit={open_form_matches?(@open_form, "edit", "note", @reading_note.id)}
        reading={true}
        notes_path={@notes_path}
      />

      <div
        :if={!@reading_note && @trip.notes != []}
        class="grid grid-cols-1 items-start gap-4 lg:grid-cols-2 2xl:grid-cols-3"
        data-note-drop-zone
      >
        <.live_component
          :for={note <- @trip.notes}
          module={Note}
          id={"note-#{note.id}"}
          trip={@trip}
          note={note}
          can_edit={@can_edit}
          edit={open_form_matches?(@open_form, "edit", "note", note.id)}
          reading={false}
          notes_path={@notes_path}
        />
      </div>
    </div>
    <Note.offline_notebook
      :if={@trip.notes != []}
      notes={@trip.notes}
      reading_note={@reading_note}
    />
    """
  end

  attr(:trip, Trip, required: true)
  attr(:budget, Money, required: true)
  attr(:display_currency, :string, required: true)
  attr(:destinations, :list, required: true)
  attr(:destinations_outside, :list, required: true)
  attr(:transfers, :list, required: true)
  attr(:transfers_outside, :list, required: true)
  attr(:accommodations, :list, required: true)
  attr(:accommodations_outside, :list, required: true)
  attr(:current_user, HamsterTravel.Accounts.User, default: nil)
  attr(:can_edit, :boolean, required: true)
  attr(:open_form, :map, default: nil)

  attr(:currency_options, :list, required: true)
  attr(:day_projection, :map, required: true)

  attr(:tab_budget, Money, required: true)

  attr(:photo_count, :integer, default: nil)

  def tab_itinerary(assigns) do
    ~H"""
    <div phx-hook="TransferDragDrop" id="trip-itinerary" data-can-edit={to_string(@can_edit)}>
      <.tab_budget
        budget={@budget}
        display_currency={@display_currency}
        secondary_budget={@tab_budget}
        photo_count={@photo_count}
        secondary_label={gettext("Transfers and hotels")}
      />

      <.toggle
        :if={
          Enum.any?(@destinations_outside) ||
            Enum.any?(@accommodations_outside) ||
            Enum.any?(@transfers_outside)
        }
        label={gettext("Some items are scheduled outside of the trip duration")}
        class="mt-4"
      >
        <.section_header
          :if={Enum.any?(@destinations_outside)}
          icon="hero-map-pin"
          label={gettext("Places")}
          class="mb-2"
        />
        <.destinations_list
          trip={@trip}
          destinations={@destinations_outside}
          day_index={0}
          scope="itinerary"
          can_edit={@can_edit}
          open_form={@open_form}
        />

        <.section_header
          :if={Enum.any?(@accommodations_outside)}
          icon="hero-home"
          label={gettext("Hotel")}
          class="mb-2"
        />
        <.accommodations_list
          trip={@trip}
          currency_options={@currency_options}
          accommodations={@accommodations_outside}
          display_currency={@display_currency}
          day_index={0}
          can_edit={@can_edit}
          open_form={@open_form}
          current_user={@current_user}
        />

        <.section_header
          :if={Enum.any?(@transfers_outside)}
          icon="hero-arrows-right-left"
          label={gettext("Transfers")}
          class="mb-2"
        />
        <div
          class="transfers-column min-h-0 sm:min-h-[100px] flex flex-col gap-y-3 sm:gap-y-8"
          data-transfer-drop-zone
          data-target-day="outside"
        >
          <.transfers_list
            trip={@trip}
            currency_options={@currency_options}
            transfers={@transfers_outside}
            current_user={@current_user}
            display_currency={@display_currency}
            day_index={-1}
            can_edit={@can_edit}
            open_form={@open_form}
          />
        </div>
        <div :if={@can_edit} class="flex justify-start mt-4">
          <.button
            color="danger"
            size="xs"
            phx-click="delete_outside_itinerary"
            data-confirm={
              gettext("Delete all places, hotels, and transfers scheduled outside this trip?")
            }
          >
            <.icon_text icon="hero-trash" label={gettext("Delete all")} />
          </.button>
        </div>
      </.toggle>

      <table class="sm:mt-4 sm:table-auto sm:border-collapse sm:border sm:border-slate-500 sm:w-full">
        <thead>
          <tr class="hidden sm:table-row">
            <th class="border border-slate-600 px-2 py-4 text-left w-1/12">{gettext("Day")}</th>
            <th class="border border-slate-600 px-2 py-4 text-left w-1/6">
              {gettext("Places")}
            </th>
            <th class="border border-slate-600 px-2 py-4 text-left w-1/3">
              {gettext("Transfers")}
            </th>
            <th class="border border-slate-600 px-2 py-4 text-left w-1/3">{gettext("Hotel")}</th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={i <- 0..(@trip.duration - 1)}
            class="flex flex-col gap-y-1 mt-4 sm:table-row sm:gap-y-0 sm:mt-0"
          >
            <td class="sm:border sm:border-slate-600 sm:px-2 sm:py-4 align-top">
              <div class="flex flex-col items-start gap-y-2">
                <.day_heading
                  day_index={i}
                  start_date={@trip.start_date}
                  class="sm:text-base sm:font-normal"
                />
                <button
                  :if={@can_edit && @trip.duration > 1}
                  id={"open-reorder-days-#{i}"}
                  type="button"
                  phx-click="open_reorder_days_modal"
                  class="hidden sm:inline-block text-sm font-normal underline text-zinc-500 hover:text-zinc-700 dark:text-zinc-400 dark:hover:text-zinc-200"
                >
                  {gettext("Move")}
                </button>
              </div>
            </td>
            <td class="sm:border sm:border-slate-600 sm:px-2 sm:py-4 align-top">
              <div class="flex flex-col gap-y-1">
                <.section_header
                  :if={Enum.any?(Map.get(@day_projection.destinations, i, []))}
                  icon="hero-map-pin"
                  label={gettext("Places")}
                  class="mb-2 sm:hidden"
                />
                <.destinations_list
                  trip={@trip}
                  destinations={Map.get(@day_projection.destinations, i, [])}
                  day_index={i}
                  scope="itinerary"
                  can_edit={@can_edit}
                  open_form={@open_form}
                />
                <.live_component
                  :if={@can_edit}
                  module={DestinationNew}
                  id={"destination-new-#{i}"}
                  trip={@trip}
                  day_index={i}
                  can_edit={@can_edit}
                  edit={
                    open_form_matches?(
                      @open_form,
                      "new",
                      "destination",
                      "destination-new-#{i}"
                    )
                  }
                />
              </div>
            </td>
            <td class="sm:border sm:border-slate-600 sm:px-2 sm:py-4 align-top">
              <.section_header
                :if={Enum.any?(Map.get(@day_projection.transfers, i, []))}
                icon="hero-arrows-right-left"
                label={gettext("Transfers")}
                class="mb-2 sm:hidden"
              />
              <div
                class="transfers-column min-h-0 sm:min-h-[100px] flex flex-col gap-y-3"
                data-transfer-drop-zone
                data-target-day={i}
              >
                <.transfers_list
                  trip={@trip}
                  currency_options={@currency_options}
                  transfers={Map.get(@day_projection.transfers, i, [])}
                  current_user={@current_user}
                  display_currency={@display_currency}
                  day_index={i}
                  can_edit={@can_edit}
                  open_form={@open_form}
                />
                <.live_component
                  :if={@can_edit}
                  module={TransferNew}
                  id={"transfer-new-#{i}"}
                  trip={@trip}
                  currency_options={@currency_options}
                  current_user={@current_user}
                  day_index={i}
                  can_edit={@can_edit}
                  edit={open_form_matches?(@open_form, "new", "transfer", "transfer-new-#{i}")}
                />
              </div>
            </td>
            <td class="sm:border sm:border-slate-600 sm:px-2 sm:py-4 align-top">
              <div class="flex flex-col gap-y-1">
                <.section_header
                  :if={Enum.any?(Map.get(@day_projection.accommodations, i, []))}
                  icon="hero-home"
                  label={gettext("Hotel")}
                  class="mb-2 sm:hidden"
                />
                <.accommodations_list
                  trip={@trip}
                  currency_options={@currency_options}
                  accommodations={Map.get(@day_projection.accommodations, i, [])}
                  display_currency={@display_currency}
                  day_index={i}
                  can_edit={@can_edit}
                  open_form={@open_form}
                  current_user={@current_user}
                />
                <.live_component
                  :if={@can_edit}
                  module={AccommodationNew}
                  id={"accommodation-new-#{i}"}
                  trip={@trip}
                  currency_options={@currency_options}
                  day_index={i}
                  can_edit={@can_edit}
                  edit={
                    open_form_matches?(
                      @open_form,
                      "new",
                      "accommodation",
                      "accommodation-new-#{i}"
                    )
                  }
                />
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr(:trip, Trip, required: true)
  attr(:budget, Money, required: true)
  attr(:display_currency, :string, required: true)
  attr(:destinations, :list, required: true)
  attr(:destinations_outside, :list, required: true)
  attr(:activities, :list, required: true)
  attr(:activities_outside, :list, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:open_form, :map, default: nil)

  attr(:currency_options, :list, required: true)
  attr(:day_projection, :map, required: true)

  attr(:tab_budget, Money, required: true)

  attr(:photo_count, :integer, default: nil)

  attr(:current_user, HamsterTravel.Accounts.User, default: nil)

  def tab_activity(assigns) do
    ~H"""
    <div
      id={"activities-#{@trip.id}"}
      phx-hook="ActivityDragDrop"
      data-can-edit={to_string(@can_edit)}
    >
      <.tab_budget
        budget={@budget}
        display_currency={@display_currency}
        secondary_budget={@tab_budget}
        photo_count={@photo_count}
        secondary_label={gettext("Activities")}
      />

      <.toggle
        :if={Enum.any?(@destinations_outside) || Enum.any?(@activities_outside)}
        label={gettext("Some items are scheduled outside of the trip duration")}
        class="mt-4"
      >
        <.destinations_list
          trip={@trip}
          destinations={@destinations_outside}
          day_index={0}
          scope="activities"
          can_edit={@can_edit}
          open_form={@open_form}
        />

        <div
          :if={Enum.any?(@activities_outside)}
          class="activities-column min-h-0 sm:min-h-[100px] flex flex-col gap-y-2"
        >
          <div
            class="flex flex-col gap-y-1"
            data-activity-drop-zone
            data-target-day="outside"
          >
            <.activities_list
              activities={@activities_outside}
              day_index={-1}
              trip={@trip}
              currency_options={@currency_options}
              display_currency={@display_currency}
              can_edit={@can_edit}
              open_form={@open_form}
              current_user={@current_user}
            />
          </div>
        </div>
        <div :if={@can_edit} class="flex justify-start mt-4">
          <.button
            color="danger"
            size="xs"
            phx-click="delete_outside_activities"
            data-confirm={gettext("Delete all items scheduled outside this trip on this tab?")}
          >
            <.icon_text icon="hero-trash" label={gettext("Delete all")} />
          </.button>
        </div>
      </.toggle>

      <div class="flex flex-col gap-y-4 mt-4">
        <div :for={i <- 0..(@trip.duration - 1)} class="flex flex-col gap-y-1">
          <.day_heading
            day_index={i}
            start_date={@trip.start_date}
            class="w-full max-w-3xl rounded-md py-1 text-left font-bold text-zinc-950 dark:text-zinc-50 3xl:max-w-6xl"
          />
          <div class="flex flex-col gap-y-1 sm:flex-row sm:gap-x-4 sm:gap-y-0">
            <.destinations_list
              trip={@trip}
              destinations={Map.get(@day_projection.destinations, i, [])}
              day_index={i}
              scope="activities"
              can_edit={@can_edit}
              open_form={@open_form}
            />
          </div>

          <div class="flex flex-col gap-y-1 min-h-8">
            <div class="flex flex-col gap-y-1" data-activity-drop-zone data-target-day={i}>
              <.activities_list
                activities={Map.get(@day_projection.activities, i, [])}
                day_index={i}
                trip={@trip}
                currency_options={@currency_options}
                display_currency={@display_currency}
                can_edit={@can_edit}
                open_form={@open_form}
                current_user={@current_user}
              />
              <.live_component
                :if={@can_edit}
                module={ActivityNew}
                id={"activity-new-#{i}"}
                trip={@trip}
                currency_options={@currency_options}
                day_index={i}
                can_edit={@can_edit}
                position={length(Map.get(@day_projection.activities, i, [])) + 1}
                edit={open_form_matches?(@open_form, "new", "activity", "activity-new-#{i}")}
              />
            </div>
          </div>
          <hr class="my-0" />
        </div>
      </div>
    </div>
    """
  end

  attr(:trip, Trip, required: true)
  attr(:budget, Money, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:current_user, HamsterTravel.Accounts.User, default: nil)
  attr(:open_form, :map, default: nil)

  attr(:currency_options, :list, required: true)
  attr(:day_projection, :map, required: true)

  attr(:budget_report, :map, required: true)

  attr(:photo_count, :integer, default: nil)

  def tab_budget_view(assigns) do
    ~H"""
    <div id={"budget-#{@trip.id}"} class="trip-budget-ledger flex flex-col gap-y-6">
      <.tab_budget budget={@budget} display_currency={@display_currency} photo_count={@photo_count} />
      <.financial_report report={@budget_report} />

      <.budget_section
        :if={@can_edit || Enum.any?(@trip.budget_categories)}
        icon="hero-tag"
        title={gettext("Categories")}
      >
        <.live_component
          :for={category <- @trip.budget_categories}
          module={BudgetCategory}
          id={"budget-category-#{category.id}"}
          category={category}
          trip={@trip}
          current_user={@current_user}
          currency_options={@currency_options}
          display_currency={@display_currency}
          can_edit={@can_edit}
          edit={open_form_matches?(@open_form, "edit", "budget-category", category.id)}
        />
        <.live_component
          module={BudgetCategoryNew}
          id={"budget-category-new-#{@trip.id}"}
          trip={@trip}
          currency_options={@currency_options}
          can_edit={@can_edit}
          edit={
            open_form_matches?(
              @open_form,
              "new",
              "budget-category",
              "budget-category-new-#{@trip.id}"
            )
          }
        />
      </.budget_section>

      <.budget_section
        :if={Enum.any?(budget_accommodations(@trip))}
        icon="hero-home"
        title={gettext("Hotels")}
      >
        <.live_component
          :for={accommodation <- budget_accommodations(@trip)}
          module={BudgetExpense}
          id={"budget-expense-hotel-#{accommodation.expense.id}"}
          trip={@trip}
          currency_options={@currency_options}
          source="hotel"
          source_item={accommodation}
          label={accommodation_budget_label(accommodation)}
          expense={accommodation.expense}
          display_currency={@display_currency}
          can_edit={@can_edit}
          edit={
            open_form_matches?(
              @open_form,
              "edit",
              "budget-expense",
              "hotel:#{accommodation.expense.id}"
            )
          }
        />
      </.budget_section>

      <.toggle
        :if={@day_projection.budget_days_outside != []}
        id="budget-outside-trip-duration"
        label={gettext("Some items are scheduled outside of the trip duration")}
      >
        <.budget_days
          days={@day_projection.budget_days_outside}
          trip={@trip}
          day_projection={@day_projection}
          currency_options={@currency_options}
          display_currency={@display_currency}
          can_edit={@can_edit}
          open_form={@open_form}
        />
      </.toggle>

      <.budget_days
        days={0..(@trip.duration - 1)}
        trip={@trip}
        day_projection={@day_projection}
        currency_options={@currency_options}
        display_currency={@display_currency}
        can_edit={@can_edit}
        open_form={@open_form}
      />
    </div>
    """
  end

  attr(:days, :any, required: true)
  attr(:trip, Trip, required: true)
  attr(:day_projection, :map, required: true)
  attr(:currency_options, :list, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:open_form, :map, default: nil)

  defp budget_days(assigns) do
    ~H"""
    <div class="flex flex-col gap-y-8">
      <div :for={day_index <- @days} class="flex flex-col gap-y-3">
        <.day_heading
          day_index={day_index}
          start_date={@trip.start_date}
          class="max-w-3xl rounded-md py-2 text-left font-bold text-zinc-950 dark:text-zinc-50 3xl:max-w-6xl"
        />

        <.budget_day_group
          :if={Enum.any?(Map.get(@day_projection.budget_transfers, day_index, []))}
          icon="hero-arrows-right-left"
          title={gettext("Transfers")}
        >
          <.live_component
            :for={transfer <- Map.get(@day_projection.budget_transfers, day_index, [])}
            module={BudgetExpense}
            id={"budget-expense-transfer-#{transfer.expense.id}"}
            trip={@trip}
            currency_options={@currency_options}
            source="transfer"
            source_item={transfer}
            label={transfer_budget_label(transfer)}
            expense={transfer.expense}
            display_currency={@display_currency}
            can_edit={@can_edit}
            edit={
              open_form_matches?(
                @open_form,
                "edit",
                "budget-expense",
                "transfer:#{transfer.expense.id}"
              )
            }
          />
        </.budget_day_group>

        <.budget_day_group
          :if={Enum.any?(Map.get(@day_projection.budget_activities, day_index, []))}
          icon="hero-ticket"
          title={gettext("Activities")}
        >
          <.live_component
            :for={activity <- Map.get(@day_projection.budget_activities, day_index, [])}
            module={BudgetExpense}
            id={"budget-expense-activity-#{activity.expense.id}"}
            trip={@trip}
            currency_options={@currency_options}
            source="activity"
            source_item={activity}
            label={activity.name}
            expense={activity.expense}
            display_currency={@display_currency}
            can_edit={@can_edit}
            edit={
              open_form_matches?(
                @open_form,
                "edit",
                "budget-expense",
                "activity:#{activity.expense.id}"
              )
            }
          />
        </.budget_day_group>

        <.budget_day_group
          :if={Map.has_key?(@day_projection.budget_day_expenses, day_index)}
          icon="hero-banknotes"
          title={gettext("Day expenses")}
        >
          <.day_expenses_list
            day_expenses={Map.get(@day_projection.budget_day_expenses, day_index, [])}
            day_index={day_index}
            trip={@trip}
            currency_options={@currency_options}
            display_currency={@display_currency}
            can_edit={@can_edit}
            open_form={@open_form}
          />
        </.budget_day_group>

        <.live_component
          :if={@can_edit && day_index < @trip.duration}
          module={DayExpenseNew}
          id={"day-expense-new-#{day_index}"}
          trip={@trip}
          currency_options={@currency_options}
          day_index={day_index}
          can_edit={@can_edit}
          edit={
            open_form_matches?(
              @open_form,
              "new",
              "day-expense",
              "day-expense-new-#{day_index}"
            )
          }
        />

        <hr />
      </div>
    </div>
    """
  end

  attr(:trip, Trip, required: true)
  attr(:destinations, :list, required: true)
  attr(:day_index, :integer, required: true)
  attr(:scope, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:open_form, :map, default: nil)

  def destinations_list(assigns) do
    ~H"""
    <.live_component
      :for={destination <- @destinations}
      module={Destination}
      id={destination_component_id(@scope, destination.id, @day_index)}
      trip={@trip}
      destination={destination}
      day_index={@day_index}
      can_edit={@can_edit}
      edit={
        open_form_matches_component?(
          @open_form,
          "edit",
          "destination",
          destination.id,
          destination_component_id(@scope, destination.id, @day_index)
        )
      }
    />
    """
  end

  attr(:budget, Money, required: true)
  attr(:display_currency, :string, required: true)

  attr(:secondary_budget, Money, default: nil)
  attr(:secondary_label, :string, default: nil)
  attr(:photo_count, :integer, default: nil)

  def tab_budget(assigns) do
    ~H"""
    <div
      data-trip-budget
      class="budget-total mt-4 flex items-start justify-between gap-3 sm:mt-8 sm:items-center"
    >
      <div class="flex min-h-11 min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-1 sm:min-h-9">
        <div class="flex flex-wrap items-baseline gap-1 text-base font-semibold min-[360px]:gap-2 min-[360px]:text-xl">
          <.icon
            name="hero-wallet"
            class="h-4 w-4 self-center text-amber-600 dark:text-amber-400 min-[360px]:h-5 min-[360px]:w-5"
          />
          <.money_display money={@budget} display_currency={@display_currency} />
        </div>
        <div
          :if={@secondary_budget}
          data-tab-budget
          class="flex flex-wrap items-baseline gap-2 text-sm text-zinc-500 dark:text-zinc-400"
        >
          <span>{@secondary_label}</span>
          <.money_display money={@secondary_budget} display_currency={@display_currency} />
        </div>
      </div>
      <button
        :if={@photo_count != nil}
        type="button"
        id="trip-open-gallery"
        phx-click="open"
        phx-target="#trip-photo-gallery"
        aria-label={gettext("Trip photos")}
        title={gettext("Trip photos")}
        aria-haspopup="dialog"
        aria-controls="trip-photo-dialog"
        class="inline-flex min-h-11 shrink-0 items-center justify-center gap-2 rounded-md border border-zinc-300 bg-white px-3 text-sm font-medium text-zinc-700 shadow-sm hover:bg-zinc-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500 dark:border-zinc-600 dark:bg-zinc-800 dark:text-zinc-200 dark:hover:bg-zinc-700 sm:min-h-9"
      >
        <.icon name="hero-photo" class="h-4 w-4" />
        <span class="whitespace-nowrap tabular-nums">
          {ngettext("%{count} photo", "%{count} photos", @photo_count)}
        </span>
      </button>
    </div>
    """
  end

  defp budget_section_family("hero-home"), do: "travel"
  defp budget_section_family("hero-tag"), do: "other"
  defp budget_section_family(_icon), do: "activities"

  attr(:icon, :string, required: true)
  attr(:title, :string, required: true)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  def budget_section(assigns) do
    ~H"""
    <section
      data-budget-family={budget_section_family(@icon)}
      class={CoreComponents.build_class(["budget-ledger-section flex flex-col gap-y-1", @class])}
    >
      <.section_header icon={@icon} label={@title} class="!mt-0" />
      <div class="flex flex-col gap-y-1">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  attr(:icon, :string, required: true)
  attr(:title, :string, required: true)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  def budget_day_group(assigns) do
    ~H"""
    <div
      data-budget-family={budget_day_family(@icon)}
      class={
        CoreComponents.build_class([
          "budget-day-group flex w-full flex-col gap-y-1",
          @class
        ])
      }
    >
      <.section_header icon={@icon} label={@title} class="!mt-0" />
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp budget_day_family("hero-arrows-right-left"), do: "travel"
  defp budget_day_family("hero-paper-airplane"), do: "travel"
  defp budget_day_family("hero-ticket"), do: "activities"
  defp budget_day_family(_icon), do: "other"

  attr(:start_date, Date, default: nil)
  attr(:day_index, :integer, required: true)
  attr(:class, :string, default: nil)

  def day_heading(assigns) do
    ~H"""
    <div class={
      CoreComponents.build_class([
        "text-xl font-semibold text-zinc-900 dark:text-zinc-100",
        @class
      ])
    }>
      <.day_label day_index={@day_index} start_date={@start_date} />
    </div>
    """
  end

  attr(:start_date, Date, default: nil)
  attr(:day_index, :integer, required: true)

  def day_label(%{start_date: nil} = assigns) do
    ~H"""
    {gettext("Day")} {@day_index + 1}
    """
  end

  def day_label(assigns) do
    ~H"""
    {Formatter.date_with_weekday(Date.add(@start_date, @day_index))}
    """
  end

  attr(:trip, Trip, required: true)
  attr(:transfers, :list, required: true)
  attr(:current_user, HamsterTravel.Accounts.User, default: nil)
  attr(:day_index, :integer, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:currency_options, :list, required: true)
  attr(:open_form, :map, default: nil)

  def transfers_list(assigns) do
    ~H"""
    <.live_component
      :for={transfer <- @transfers}
      :key={transfer.id}
      module={Transfer}
      id={"transfer-#{transfer.id}-day-#{@day_index}"}
      trip={@trip}
      currency_options={@currency_options}
      transfer={transfer}
      current_user={@current_user}
      display_currency={@display_currency}
      day_index={@day_index}
      can_edit={@can_edit}
      edit={open_form_matches?(@open_form, "edit", "transfer", transfer.id)}
    />
    """
  end

  attr(:trip, Trip, required: true)
  attr(:accommodations, :list, required: true)
  attr(:day_index, :integer, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:currency_options, :list, required: true)
  attr(:open_form, :map, default: nil)

  attr(:current_user, HamsterTravel.Accounts.User, default: nil)

  def accommodations_list(assigns) do
    ~H"""
    <.live_component
      :for={accommodation <- @accommodations}
      module={Accommodation}
      current_user={@current_user}
      id={accommodation_component_id(accommodation.id, @day_index)}
      trip={@trip}
      currency_options={@currency_options}
      accommodation={accommodation}
      display_currency={@display_currency}
      day_index={@day_index}
      can_edit={@can_edit}
      edit={
        open_form_matches_component?(
          @open_form,
          "edit",
          "accommodation",
          accommodation.id,
          accommodation_component_id(accommodation.id, @day_index)
        )
      }
    />
    """
  end

  attr(:activities, :list, required: true)
  attr(:day_index, :integer, required: true)
  attr(:trip, Trip, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:currency_options, :list, required: true)
  attr(:open_form, :map, default: nil)

  attr(:current_user, HamsterTravel.Accounts.User, default: nil)

  def activities_list(assigns) do
    ~H"""
    <.live_component
      :for={{activity, index} <- Enum.with_index(@activities)}
      :key={activity.id}
      module={Activity}
      current_user={@current_user}
      id={"activities-#{activity.id}-day-#{@day_index}"}
      activity={activity}
      trip={@trip}
      currency_options={@currency_options}
      display_currency={@display_currency}
      index={index}
      can_edit={@can_edit}
      edit={open_form_matches?(@open_form, "edit", "activity", activity.id)}
    />
    """
  end

  attr(:day_expenses, :list, required: true)
  attr(:day_index, :integer, required: true)
  attr(:trip, Trip, required: true)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, required: true)
  attr(:draggable, :boolean, default: false)
  attr(:currency_options, :list, required: true)
  attr(:open_form, :map, default: nil)

  def day_expenses_list(assigns) do
    ~H"""
    <.live_component
      :for={day_expense <- @day_expenses}
      module={DayExpense}
      id={"day-expenses-#{day_expense.id}-day-#{@day_index}"}
      day_expense={day_expense}
      trip={@trip}
      currency_options={@currency_options}
      display_currency={@display_currency}
      can_edit={@can_edit}
      draggable={@draggable}
      edit={open_form_matches?(@open_form, "edit", "day-expense", day_expense.id)}
    />
    """
  end

  attr(:trip, Trip, required: true)
  attr(:item_types, :list, required: true)
  attr(:day_orders, :map, required: true)
  attr(:error, :string, default: nil)

  def reorder_days_modal(assigns) do
    assigns =
      assign(assigns, :item_type_options, [
        {:destinations, gettext("Places")},
        {:accommodations, gettext("Hotels")},
        {:transfers, gettext("Transfers")},
        {:activities, gettext("Activities")},
        {:day_expenses, gettext("Expenses")}
      ])

    ~H"""
    <div class="mx-auto w-full max-w-6xl">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <h3
          id="trip-reorder-days-modal-title"
          class="text-2xl font-semibold text-zinc-900 dark:text-zinc-100"
        >
          {gettext("Change day order")}
        </h3>
        <div class="flex items-center gap-2">
          <.button
            id="cancel-day-order"
            type="button"
            color="light"
            phx-click="close_reorder_days_modal"
          >
            {gettext("Cancel")}
          </.button>
          <.button
            id="save-day-order"
            type="button"
            color="primary"
            phx-click="save_day_order"
            phx-disable-with={gettext("Save")}
            disabled={map_size(@day_orders) == 0}
          >
            {gettext("Save")}
          </.button>
        </div>
      </div>

      <p
        id="trip-reorder-days-modal-description"
        class="mt-2 text-sm text-zinc-600 dark:text-zinc-300"
      >
        {gettext("Choose which items to move together when changing the day order.")}
      </p>

      <p :if={@error} role="alert" class="mt-2 text-sm text-rose-600 dark:text-rose-400">
        {@error}
      </p>

      <form id="day-move-types-form" phx-change="select_day_move_types" class="mt-4">
        <fieldset>
          <legend class="text-sm font-medium text-zinc-900 dark:text-zinc-100">
            {gettext("Items to move")}
          </legend>
          <input type="hidden" name="item_types[]" value="" />
          <div class="mt-2 flex flex-wrap gap-x-6 gap-y-3">
            <label
              :for={{type, label} <- @item_type_options}
              class="flex items-center gap-2 text-sm text-zinc-700 dark:text-zinc-300"
            >
              <input
                id={"day-move-type-#{type}"}
                type="checkbox"
                name="item_types[]"
                value={type}
                checked={type in @item_types}
                class="rounded-sm border-zinc-300 text-primary-600 focus:ring-primary-500 dark:border-zinc-600"
              />
              {label}
            </label>
          </div>
        </fieldset>
        <p :if={@item_types == []} class="mt-2 text-sm text-zinc-600 dark:text-zinc-300" role="status">
          {gettext("Select at least one item type.")}
        </p>
      </form>

      <div class="mt-6 overflow-x-auto">
        <div class="min-w-[920px] rounded-lg border border-zinc-200 bg-white dark:border-zinc-700 dark:bg-zinc-900">
          <div class="grid grid-cols-[84px_180px_1fr_1fr_1fr_1fr] gap-x-4 border-b border-zinc-200 px-4 py-3 text-xs font-semibold uppercase tracking-wide text-zinc-500 dark:border-zinc-700 dark:text-zinc-400">
            <div>{gettext("Move")}</div>
            <div>{gettext("Day")}</div>
            <div>{gettext("Places")}</div>
            <div>{gettext("Transfers")}</div>
            <div>{gettext("Activities")}</div>
            <div>{gettext("Expenses")}</div>
          </div>

          <div
            :for={day_index <- 0..(@trip.duration - 1)}
            id={"reorder-day-#{day_index}"}
            class="grid grid-cols-[84px_180px_1fr_1fr_1fr_1fr] gap-x-4 border-b border-zinc-100 px-4 py-3 text-sm last:border-b-0 dark:border-zinc-800"
          >
            <div class="flex items-center gap-1">
              <button
                id={"move-day-up-#{day_index}"}
                type="button"
                phx-click="stage_day_move"
                phx-value-from_day_index={day_index}
                phx-value-to_day_index={day_index - 1}
                disabled={day_index == 0 or @item_types == []}
                class="inline-flex h-8 w-8 items-center justify-center rounded-md border border-zinc-300 text-zinc-600 disabled:cursor-not-allowed disabled:opacity-40 hover:bg-zinc-100 dark:border-zinc-700 dark:text-zinc-300 dark:hover:bg-zinc-800"
                aria-label={gettext("Move day up")}
              >
                <.icon name="hero-chevron-up" class="h-4 w-4" />
              </button>
              <button
                id={"move-day-down-#{day_index}"}
                type="button"
                phx-click="stage_day_move"
                phx-value-from_day_index={day_index}
                phx-value-to_day_index={day_index + 1}
                disabled={day_index == @trip.duration - 1 or @item_types == []}
                class="inline-flex h-8 w-8 items-center justify-center rounded-md border border-zinc-300 text-zinc-600 disabled:cursor-not-allowed disabled:opacity-40 hover:bg-zinc-100 dark:border-zinc-700 dark:text-zinc-300 dark:hover:bg-zinc-800"
                aria-label={gettext("Move day down")}
              >
                <.icon name="hero-chevron-down" class="h-4 w-4" />
              </button>
            </div>
            <div class="font-medium text-zinc-900 dark:text-zinc-100">
              <.day_label day_index={day_index} start_date={@trip.start_date} />
            </div>
            <div class="text-zinc-700 dark:text-zinc-300">
              {reorder_day_places_summary(
                @trip,
                preview_day_index(@day_orders, :destinations, day_index)
              )}
            </div>
            <div class="text-zinc-700 dark:text-zinc-300">
              {reorder_day_transfers_summary(
                @trip,
                preview_day_index(@day_orders, :transfers, day_index)
              )}
            </div>
            <div class="text-zinc-700 dark:text-zinc-300">
              {reorder_day_activities_summary(
                @trip,
                preview_day_index(@day_orders, :activities, day_index)
              )}
            </div>
            <div class="text-zinc-700 dark:text-zinc-300">
              {reorder_day_expenses_summary(
                @trip,
                preview_day_index(@day_orders, :day_expenses, day_index)
              )}
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  attr(:trip, Trip, required: true)
  attr(:uploads, :map, required: true)
  attr(:cover_upload_errors, :list, default: [])

  def cover_upload(assigns) do
    ~H"""
    <form id="cover-upload-form" phx-change="validate_cover" class="w-full sm:w-72">
      <div
        :if={!Planning.cover_present?(@trip.cover)}
        class="w-full rounded-xl border border-dashed border-zinc-200/80 bg-white/80 px-4 py-5 text-sm text-zinc-600 shadow-xs dark:border-zinc-700 dark:bg-zinc-900/40 dark:text-zinc-300"
        phx-drop-target={@uploads.cover.ref}
        data-cover-dropzone
      >
        <div class="flex flex-col gap-2">
          <span class="text-xs uppercase tracking-wide text-zinc-500 dark:text-zinc-400">
            {gettext("Add cover")}
          </span>
          <span class="text-xs text-zinc-500 dark:text-zinc-400">
            {gettext("Drag and drop or choose a file.")}
          </span>
          <label
            for={@uploads.cover.ref}
            class="pc-button pc-button--secondary-light pc-button--xs pc-button--radius-md pc-button--with-icon w-fit cursor-pointer"
          >
            <.icon name="hero-arrow-up-tray" class="pc-button__spinner-icon--sm" />
            {gettext("Choose image")}
          </label>
        </div>
      </div>

      <.live_file_input
        upload={@uploads.cover}
        class="sr-only"
        aria-label={Planning.cover_present?(@trip.cover) && gettext("Change cover")}
      />

      <div
        :for={entry <- @uploads.cover.entries}
        class="mt-3 text-xs text-zinc-500 dark:text-zinc-400"
      >
        <div class="flex items-center gap-2">
          <span class="font-semibold">{entry.client_name}</span>
          <progress value={entry.progress} max="100" class="h-1 w-32 accent-secondary-500" />
          <span>{entry.progress}%</span>
        </div>
        <p
          :for={err <- upload_errors(@uploads.cover, entry)}
          role="alert"
          class="mt-1 text-xs font-semibold text-rose-600"
        >
          {cover_error(err)}
        </p>
      </div>

      <p
        :for={err <- @cover_upload_errors}
        role="alert"
        class="mt-2 text-xs font-semibold text-rose-600"
      >
        {cover_error(err)}
      </p>

      <p
        :if={cover_uploading?(@uploads.cover)}
        class="mt-3 text-xs font-semibold text-zinc-500 dark:text-zinc-400"
      >
        {gettext("Uploading...")}
      </p>
    </form>
    """
  end

  attr(:participants, :list, required: true)
  attr(:removable_participant_ids, :list, default: [])
  attr(:can_add_participants, :boolean, default: false)
  attr(:class, :string, default: nil)

  def trip_participants(assigns) do
    ~H"""
    <div id="trip-participants" class={["flex flex-wrap items-center gap-3", @class]}>
      <div
        :for={participant <- @participants}
        id={"trip-participant-#{participant.id}"}
        class="group relative flex shrink-0"
      >
        <.user_avatar
          user={participant}
          class="ring-2 ring-white dark:ring-zinc-900"
        />
        <button
          :if={participant.id in @removable_participant_ids}
          type="button"
          phx-click="remove_trip_participant"
          phx-value-user_id={participant.id}
          data-confirm={gettext("Remove this participant from the trip?")}
          class="absolute z-10 inline-flex h-5 w-5 items-center justify-center rounded-full border border-zinc-300 bg-zinc-100 text-zinc-500 shadow-md transition-colors hover:bg-zinc-200 hover:text-zinc-700 dark:border-zinc-700 dark:bg-zinc-800 dark:text-zinc-300 dark:hover:bg-zinc-700"
          style="right: -0.5rem; top: -0.25rem;"
          aria-label={gettext("Remove participant")}
        >
          <.icon name="hero-trash" class="h-3 w-3" />
        </button>
      </div>

      <div
        :if={@can_add_participants}
        id="trip-add-participant"
        class="relative"
      >
        <button
          id="trip-open-invite-modal"
          type="button"
          phx-click="open_invite_participant_modal"
          class="group inline-flex h-8 w-8 items-center justify-center rounded-full border border-zinc-300 bg-white text-zinc-600 shadow-xs transition-all hover:shadow-md dark:border-zinc-700 dark:bg-zinc-900 dark:text-zinc-300"
          aria-label={gettext("Invite friend")}
        >
          <.icon name="hero-plus" class="h-5 w-5" />
        </button>
      </div>
    </div>
    """
  end

  attr(:available_participants, :list, default: [])

  def invite_participant_modal(assigns) do
    ~H"""
    <div class="mx-auto w-full max-w-2xl" x-data="{ search: '' }">
      <div class="space-y-4">
        <div class="text-xl sm:text-2xl font-semibold tracking-tight text-zinc-900 dark:text-zinc-100">
          {gettext("Invite friend")}
        </div>

        <div class="text-sm font-medium text-zinc-600 dark:text-zinc-300">
          {gettext("Select from friends")}
        </div>

        <div>
          <input
            type="text"
            x-model="search"
            placeholder={gettext("Search and select friends...")}
            class="h-11 w-full rounded-xl border border-zinc-300 bg-white px-3 text-base text-zinc-700 shadow-xs outline-hidden transition focus:border-secondary-500 focus:ring-2 focus:ring-secondary-200 dark:border-zinc-600 dark:bg-zinc-800 dark:text-zinc-200 dark:focus:ring-secondary-900"
          />
        </div>

        <div class="max-h-64 overflow-y-auto rounded-xl border border-zinc-200 bg-white p-1 dark:border-zinc-700 dark:bg-zinc-900">
          <button
            :for={friend <- @available_participants}
            id={"trip-invite-friend-#{friend.id}"}
            type="button"
            phx-click="quick_add_trip_participant"
            phx-value-user_id={friend.id}
            data-name={String.downcase(friend.name)}
            x-show="$el.dataset.name.includes(search.toLowerCase())"
            class="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left transition-colors hover:bg-zinc-50 dark:hover:bg-zinc-800"
          >
            <.avatar
              size="sm"
              src={friend.avatar_url}
              name={friend.name}
              random_color
              class="h-8! w-8!"
            />
            <span class="grow text-base leading-tight text-zinc-900 dark:text-zinc-100">
              {friend.name}
            </span>
          </button>
        </div>
      </div>
    </div>
    """
  end

  # HELPERS

  defp stage_day_move(socket, from_day_index, to_day_index) do
    %{trip: trip, day_orders: orders, day_move_types: types} = socket.assigns
    days = 0..(trip.duration - 1)

    with true <- is_map(orders),
         {:ok, from} <- Ecto.Type.cast(:integer, from_day_index),
         {:ok, to} <- Ecto.Type.cast(:integer, to_day_index),
         true <- from in days and to in days do
      original_order = Enum.to_list(days)

      orders =
        Enum.reduce(types, orders, fn type, acc ->
          {day, order} = List.pop_at(Map.get(acc, type, original_order), from)
          order = List.insert_at(order, to, day)
          if order == original_order, do: Map.delete(acc, type), else: Map.put(acc, type, order)
        end)

      assign(socket, day_orders: orders, day_reorder_error: nil)
    else
      _ -> socket
    end
  end

  defp save_day_order(socket, orders) do
    case Planning.reorder_trip_days(socket.assigns.trip, orders, socket.assigns.current_user) do
      {:ok, trip} ->
        socket
        |> assign_trip_state(trip)
        |> assign(day_orders: nil, day_reorder_error: nil)

      {:error, reason} ->
        Logger.error("Failed to save day order: #{inspect(reason)}")

        assign(
          socket,
          :day_reorder_error,
          gettext("Could not save the day order. Reopen the dialog and try again.")
        )
    end
  end

  defp preview_day_index(orders, type, day_index) do
    orders |> Map.get(type, []) |> Enum.at(day_index, day_index)
  end

  defp reorder_day_places_summary(trip, day_index) do
    Planning.items_for_day(day_index, trip.destinations)
    |> Enum.map(&Geo.city_name(&1.city))
    |> Enum.uniq()
    |> join_with_fallback(gettext("No places"))
  end

  defp reorder_day_transfers_summary(trip, day_index) do
    Planning.transfers_for_day(day_index, trip.transfers)
    |> Enum.map(&transfer_route_summary/1)
    |> join_with_fallback(gettext("No transfers"))
  end

  defp reorder_day_activities_summary(trip, day_index) do
    Planning.activities_for_day(day_index, trip.activities)
    |> Enum.map(& &1.name)
    |> join_with_fallback(gettext("No activities"))
  end

  defp reorder_day_expenses_summary(trip, day_index) do
    Planning.day_expenses_for_day(day_index, trip.day_expenses)
    |> Enum.map(& &1.name)
    |> join_with_fallback(gettext("No expenses"))
  end

  defp transfer_route_summary(transfer) do
    "#{Geo.city_name(transfer.departure_city)} - #{Geo.city_name(transfer.arrival_city)}"
  end

  defp join_with_fallback([], fallback), do: fallback
  defp join_with_fallback(values, _fallback), do: Enum.join(values, ", ")

  defp budget_accommodations(trip) do
    trip.accommodations
    |> Enum.filter(&non_zero_expense?/1)
    |> Enum.sort_by(&{&1.start_day, String.downcase(&1.name || "")})
  end

  defp non_zero_expense?(%{expense: %{price: %Money{} = price}}) do
    not Money.equal?(price, Money.new(price.currency, 0))
  end

  defp non_zero_expense?(_item), do: false

  defp accommodation_budget_label(accommodation) do
    "#{accommodation.name}, #{budget_day_range_label(accommodation.start_day, accommodation.end_day)}"
  end

  defp budget_day_range_label(start_day, end_day) when start_day == end_day do
    gettext("Day %{day}", day: start_day + 1)
  end

  defp budget_day_range_label(start_day, end_day) do
    gettext("Day %{first}-%{last}", first: start_day + 1, last: end_day + 1)
  end

  defp transfer_budget_label(transfer) do
    route = "#{Geo.city_name(transfer.departure_city)} → #{Geo.city_name(transfer.arrival_city)}"

    details =
      [transfer.carrier, transfer.vessel_number]
      |> Enum.reject(&(is_nil(&1) || &1 == ""))

    case details do
      [] -> route
      details -> "#{route}, #{Enum.join(details, " ")}"
    end
  end

  defp active_nav(%{status: "0_draft"}), do: drafts_nav_item()
  defp active_nav(_), do: plans_nav_item()

  defp add_trip_participant_to_socket(socket, participant_id) do
    %{trip: trip, current_user: current_user} = socket.assigns

    case Planning.add_trip_participant(trip, current_user, participant_id) do
      {:ok, updated_trip} ->
        socket
        |> assign_trip_state(updated_trip)
        |> assign(show_invite_participant_modal: false)

      {:error, :already_participant} ->
        put_flash(socket, :error, gettext("This user is already participating in the trip."))

      {:error, :not_in_author_friend_circle} ->
        put_flash(socket, :error, gettext("Only author's friends can be added to this trip."))

      {:error, :author_cannot_be_added} ->
        put_flash(socket, :error, gettext("The trip author is always a participant."))

      {:error, :not_participant} ->
        put_flash(socket, :error, gettext("Only trip participants can add participants."))

      {:error, :user_not_found} ->
        put_flash(socket, :error, gettext("User not found."))

      {:error, _reason} ->
        put_flash(socket, :error, gettext("Failed to add participant."))
    end
  end

  defp unauthorized_edit(socket) do
    put_flash(socket, :error, gettext("Only trip participants can edit this trip."))
  end

  defp can_edit?(_trip, nil), do: false
  defp can_edit?(trip, user), do: Planning.authorized?(:edit, trip, user)

  defp assign_projected_trip(socket, trip) do
    fields = [
      :duration,
      :destinations,
      :accommodations,
      :transfers,
      :activities,
      :day_expenses
    ]

    previous = socket.assigns[:trip]

    socket =
      if previous && Map.take(previous, fields) == Map.take(trip, fields) do
        socket
      else
        assign(socket, :day_projection, Planning.project_days(trip))
      end

    assign(socket, :trip, trip)
  end

  defp assign_trip_state(socket, %Trip{} = trip) do
    current_user = socket.assigns.current_user
    participants = trip_participant_users(trip)
    removable_participant_ids = removable_participant_ids(trip, current_user)
    available_participants = available_participants(trip)

    can_add_participants =
      can_add_participants?(trip, current_user, available_participants)

    socket
    |> assign_projected_trip(trip)
    |> assign_budget_state(trip)
    |> assign(can_edit: can_edit?(trip, current_user))
    |> assign(trip_participants: participants)
    |> assign(removable_participant_ids: removable_participant_ids)
    |> assign(can_add_participants: can_add_participants)
    |> assign(available_participants: available_participants)
  end

  defp trip_participant_users(%Trip{} = trip) do
    trip_participants =
      case trip.trip_participants do
        participants when is_list(participants) -> participants
        _ -> []
      end

    trip_participants
    |> Enum.map(& &1.user)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(&(to_string(&1.name) |> String.downcase()))
  end

  defp available_participants(%Trip{} = trip) do
    participant_ids =
      trip
      |> trip_participant_users()
      |> Enum.map(& &1.id)
      |> MapSet.new()

    trip.author_id
    |> Social.list_friends()
    |> Enum.reject(&MapSet.member?(participant_ids, &1.id))
  end

  defp can_add_participants?(_trip, nil, _available_participants), do: false

  defp can_add_participants?(trip, current_user, available_participants) do
    available_participants != [] and Planning.participant?(trip, current_user)
  end

  defp removable_participant_ids(%Trip{}, nil), do: []

  defp removable_participant_ids(%Trip{} = trip, current_user) do
    participant_ids = Enum.map(trip.trip_participants, & &1.user_id)

    cond do
      current_user.id == trip.author_id ->
        participant_ids

      current_user.id in participant_ids ->
        [current_user.id]

      true ->
        []
    end
  end

  defp activity_view(%{"view" => "map"}), do: "map"
  defp activity_view(_params), do: "list"

  defp activity_view_path(socket, view, params) do
    query =
      Map.take(params, ~w(scope city_id day))
      |> Map.merge(%{
        "tab" => "activities",
        "view" => view,
        "return_to" => socket.assigns.return_to
      })

    ~p"/trips/#{socket.assigns.trip.slug}?#{query}"
  end

  defp fetch_tab(%{"tab" => tab})
       when tab in @tabs,
       do: tab

  defp fetch_tab(_), do: "itinerary"

  defp trip_tab_path(socket, tab) do
    query = URI.encode_query(tab: tab, return_to: socket.assigns.return_to)
    ~p"/trips/#{socket.assigns.trip.slug}" <> "?#{query}"
  end

  defp desktop_tab_classes(true) do
    [
      "pc-tab__underline",
      "pc-tab__underline--is-active",
      "pc-tab__underline--with-underline-and-is-active"
    ]
  end

  defp desktop_tab_classes(false) do
    [
      "pc-tab__underline",
      "pc-tab__underline--is-not-active",
      "pc-tab__underline--with-underline-and-is-not-active"
    ]
  end

  defp return_to(%{"return_to" => return_to}, active_nav) when is_binary(return_to) do
    case URI.parse(return_to) do
      %{scheme: nil, host: nil, path: path, query: query} when path in ["/plans", "/drafts"] ->
        URI.to_string(%URI{path: path, query: query})

      _uri ->
        default_return_to(active_nav)
    end
  end

  defp return_to(_params, active_nav), do: default_return_to(active_nav)

  defp default_return_to(active_nav) do
    if active_nav == drafts_nav_item() do
      ~p"/drafts"
    else
      ~p"/plans"
    end
  end

  defp destinations_outside(trip) do
    trip.destinations
    |> Enum.filter(fn destination ->
      destination.start_day >= trip.duration
    end)
  end

  defp accommodations_outside(trip) do
    trip.accommodations
    |> Enum.filter(fn accommodation ->
      accommodation.start_day >= trip.duration
    end)
  end

  defp transfers_outside(trip) do
    trip.transfers
    |> Enum.filter(fn transfer ->
      transfer.day_index >= trip.duration
    end)
  end

  defp activities_outside(trip) do
    trip.activities
    |> Enum.filter(fn activity ->
      activity.day_index >= trip.duration
    end)
  end

  defp recover_open_form(socket) do
    case LiveStash.recover_state(socket) do
      {:recovered, recovered_socket} -> validate_recovered_open_form(recovered_socket)
      {_status, unrecovered_socket} -> unrecovered_socket
    end
  end

  defp validate_recovered_open_form(%{assigns: %{open_form: open_form}} = socket) do
    if valid_open_form?(open_form, socket.assigns) do
      socket
    else
      close_form(socket)
    end
  end

  defp valid_open_form?(
         %{
           version: 1,
           trip_id: trip_id,
           tab: tab,
           mode: mode,
           type: type,
           id: id
         } = open_form,
         %{trip: trip, active_tab: active_tab, can_edit: true}
       )
       when mode in ["new", "edit"] and type in @open_form_types and is_binary(id) do
    trip_id == trip.id and tab == active_tab and form_identity_exists?(trip, mode, type, id) and
      form_component_identity_exists?(open_form, trip, active_tab)
  end

  defp valid_open_form?(_open_form, _assigns), do: false

  defp form_component_identity_exists?(
         %{mode: "edit", type: "destination", id: id, component_id: component_id},
         trip,
         active_tab
       ) do
    case Enum.find(trip.destinations, &(to_string(&1.id) == id)) do
      nil -> false
      destination -> component_id in destination_component_ids(trip, destination, active_tab)
    end
  end

  defp form_component_identity_exists?(
         %{mode: "edit", type: "accommodation", id: id, component_id: component_id},
         trip,
         active_tab
       ) do
    case Enum.find(trip.accommodations, &(to_string(&1.id) == id)) do
      nil ->
        false

      accommodation ->
        component_id in accommodation_component_ids(trip, accommodation, active_tab)
    end
  end

  defp form_component_identity_exists?(%{mode: "edit", type: type}, _trip, _active_tab)
       when type in ["destination", "accommodation"],
       do: false

  defp form_component_identity_exists?(_open_form, _trip, _active_tab), do: true

  defp form_identity_exists?(_trip, "new", "activity", "map-new"), do: true
  defp form_identity_exists?(_trip, "new", "bookmarked-place", "bookmark-new"), do: true

  defp form_identity_exists?(trip, "new", type, id) do
    id in new_form_ids(trip, type)
  end

  defp form_identity_exists?(trip, "edit", "destination", id) do
    entity_id_exists?(trip.destinations, id)
  end

  defp form_identity_exists?(trip, "edit", "accommodation", id) do
    entity_id_exists?(trip.accommodations, id)
  end

  defp form_identity_exists?(trip, "edit", "transfer", id) do
    entity_id_exists?(trip.transfers, id)
  end

  defp form_identity_exists?(trip, "edit", "activity", id) do
    entity_id_exists?(trip.activities, id)
  end

  defp form_identity_exists?(trip, "edit", "bookmarked-place", id),
    do: entity_id_exists?(trip.bookmarked_places, id)

  defp form_identity_exists?(trip, "edit", "day-expense", id) do
    entity_id_exists?(trip.day_expenses, id)
  end

  defp form_identity_exists?(trip, "edit", "note", id) do
    entity_id_exists?(trip.notes, id)
  end

  defp form_identity_exists?(trip, "edit", "budget-category", id) do
    entity_id_exists?(trip.budget_categories, id)
  end

  defp form_identity_exists?(trip, "edit", "budget-expense", id) do
    case String.split(id, ":", parts: 2) do
      [source, expense_id] when source in @budget_expense_sources ->
        expense_id_exists?(trip, source, expense_id)

      _other ->
        false
    end
  end

  defp form_identity_exists?(_trip, _mode, _type, _id), do: false

  defp new_form_ids(trip, type)
       when type in ["destination", "accommodation", "transfer", "activity", "day-expense"] do
    for day_index <- 0..(trip.duration - 1), do: "#{type}-new-#{day_index}"
  end

  defp new_form_ids(_trip, "note"), do: ["note-new"]

  defp new_form_ids(trip, "budget-category") do
    ["budget-category-new-#{trip.id}"]
  end

  defp new_form_ids(_trip, _type), do: []

  defp entity_id_exists?(entities, id) do
    Enum.any?(entities, &(to_string(&1.id) == id))
  end

  defp expense_id_exists?(trip, "hotel", id) do
    Enum.any?(trip.accommodations, &expense_id_matches?(&1, id))
  end

  defp expense_id_exists?(trip, "transfer", id) do
    Enum.any?(trip.transfers, &expense_id_matches?(&1, id))
  end

  defp expense_id_exists?(trip, "activity", id) do
    Enum.any?(trip.activities, &expense_id_matches?(&1, id))
  end

  defp expense_id_matches?(%{expense: %{id: expense_id}}, id), do: to_string(expense_id) == id
  defp expense_id_matches?(_item, _id), do: false

  defp open_form(socket, mode, type, id) when type in @open_form_types do
    open_form(socket, mode, type, id, %{})
  end

  defp open_form(socket, mode, type, id, metadata)
       when type in @open_form_types and is_map(metadata) do
    open_form =
      %{
        version: 1,
        trip_id: socket.assigns.trip.id,
        tab: socket.assigns.active_tab,
        mode: mode,
        type: type,
        id: to_string(id)
      }
      |> Map.merge(metadata)

    socket
    |> assign(:open_form, open_form)
    |> LiveStash.stash()
  end

  defp close_form(socket) do
    socket
    |> assign(:open_form, nil)
    |> LiveStash.reset_stash()
  end

  defp maybe_clear_open_form_for_tab(socket, active_tab) do
    if socket.assigns.active_tab != active_tab and socket.assigns.open_form do
      close_form(socket)
    else
      socket
    end
  end

  defp open_form_for_tab(%{tab: tab} = open_form, tab), do: open_form
  defp open_form_for_tab(_open_form, _tab), do: nil

  defp open_form_matches?(%{mode: mode, type: type, id: form_id}, mode, type, id) do
    form_id == to_string(id)
  end

  defp open_form_matches?(_open_form, _mode, _type, _id), do: false

  defp open_form_matches_component?(
         %{mode: mode, type: type, id: form_id, component_id: form_component_id},
         mode,
         type,
         id,
         component_id
       ) do
    form_id == to_string(id) and form_component_id == to_string(component_id)
  end

  defp open_form_matches_component?(_open_form, _mode, _type, _id, _component_id), do: false

  defp destination_component_ids(trip, destination, tab) when tab in @destination_tabs do
    trip
    |> ranged_item_day_indices(destination)
    |> Enum.map(&destination_component_id(tab, destination.id, &1))
  end

  defp destination_component_ids(_trip, _destination, _tab), do: []

  defp destination_component_id(scope, destination_id, day_index) do
    "destination-#{scope}-#{destination_id}-day-#{day_index}"
  end

  defp accommodation_component_ids(trip, accommodation, "itinerary") do
    trip
    |> ranged_item_day_indices(accommodation)
    |> Enum.map(&accommodation_component_id(accommodation.id, &1))
  end

  defp accommodation_component_ids(_trip, _accommodation, _tab), do: []

  defp accommodation_component_id(accommodation_id, day_index) do
    "accommodation-#{accommodation_id}-day-#{day_index}"
  end

  defp ranged_item_day_indices(trip, item) do
    if item.start_day >= trip.duration do
      [0]
    else
      Enum.filter(0..(trip.duration - 1), &(&1 >= item.start_day && &1 <= item.end_day))
    end
  end

  defp handle_entity_event(entity_type, operation, entity, socket) do
    # Preload associations based on entity type
    entity = preload_entity_associations(entity_type, entity)

    # Get the plural form for the trip field
    entities_key = get_entities_key(entity_type)

    # Update the trip's entity list based on operation
    updated_entities =
      update_entities_list(
        Map.get(socket.assigns.trip, entities_key),
        operation,
        entity
      )

    # Update trip with new entities list and reload countries if destinations changed
    trip =
      socket.assigns.trip
      |> Map.put(entities_key, updated_entities)
      |> maybe_preload_countries(entity_type)
      |> refresh_photos_after_delete(entity_type, operation)

    # Recalculate budget if the changed entity has an expense attached
    socket =
      socket
      |> assign_projected_trip(trip)
      |> maybe_recalculate_budget(entity_type, trip)

    {:noreply, socket}
  end

  defp handle_expense_event(socket) do
    socket =
      socket
      |> refresh_budget_state(socket.assigns.trip)

    {:noreply, socket}
  end

  defp handle_budget_category_event(socket) do
    categories = Planning.list_budget_categories(socket.assigns.trip)
    trip = Map.put(socket.assigns.trip, :budget_categories, categories)

    socket =
      socket
      |> assign_projected_trip(trip)
      |> refresh_budget_state(trip)

    {:noreply, socket}
  end

  defp preload_entity_associations(type, entity),
    do: Planning.preload_itinerary_record(type, entity)

  defp get_entities_key(:destination), do: :destinations
  defp get_entities_key(:accommodation), do: :accommodations
  defp get_entities_key(:activity), do: :activities
  defp get_entities_key(:day_expense), do: :day_expenses
  defp get_entities_key(:transfer), do: :transfers

  defp maybe_preload_countries(trip, :destination), do: Planning.preload_trip_countries(trip)
  defp maybe_preload_countries(trip, _), do: trip

  defp refresh_photos_after_delete(trip, type, :deleted)
       when type in [:activity, :transfer, :accommodation] do
    %{trip | photos: Planning.list_photos(trip)}
  end

  defp refresh_photos_after_delete(trip, _type, _operation), do: trip

  defp refresh_budget_state(socket, trip) do
    trip = Map.put(trip, :expenses, Planning.list_expenses(trip))

    socket
    |> assign_projected_trip(trip)
    |> assign_budget_state(trip)
  end

  defp assign_budget_state(socket, trip) do
    assign(socket,
      budget: Planning.calculate_budget(trip),
      budget_report: Planning.budget_report(trip, socket.assigns.display_currency)
    )
  end

  defp update_entities_list(entities, :created, entity) do
    entities ++ [entity]
  end

  defp update_entities_list(entities, :updated, entity) do
    Enum.map(entities, fn existing_entity ->
      if existing_entity.id == entity.id, do: entity, else: existing_entity
    end)
  end

  defp update_entities_list(entities, :deleted, entity) do
    Enum.reject(entities, fn existing_entity ->
      existing_entity.id == entity.id
    end)
  end

  defp maybe_recalculate_budget(socket, entity_type, trip)
       when entity_type in [:accommodation, :transfer, :activity, :day_expense] do
    refresh_budget_state(socket, trip)
  end

  defp maybe_recalculate_budget(socket, _entity_type, _trip), do: socket

  defp find_transfer_in_trip(transfer_id, %Trip{transfers: transfers}) do
    Enum.find(transfers, &(Integer.to_string(&1.id) == transfer_id))
  end

  defp find_activity_in_trip(activity_id, %Trip{activities: activities}) do
    Enum.find(activities, &(Integer.to_string(&1.id) == activity_id))
  end

  defp find_day_expense_in_trip(day_expense_id, %Trip{day_expenses: day_expenses}) do
    Enum.find(day_expenses, &(Integer.to_string(&1.id) == day_expense_id))
  end

  defp find_note_in_trip(note_id, %Trip{notes: notes}) do
    Enum.find(notes, &(Integer.to_string(&1.id) == note_id))
  end

  defp ensure_int(val) when is_binary(val), do: String.to_integer(val)
  defp ensure_int(val), do: val

  defp render_trip_pdf(%Trip{} = trip, display_currency, locale) do
    set_locale(locale)
    filename = TripPdf.filename(trip.slug)

    case TripPdf.render(trip, display_currency) do
      {:ok, pdf_binary} -> {:ok, filename, pdf_binary}
      {:error, reason} -> {:error, reason}
    end
  end

  defp set_locale(locale) do
    Gettext.put_locale(HamsterTravel.Utilities.Gettext, locale)
    {:ok, _} = Elixir.Cldr.put_locale(HamsterTravelWeb.Cldr, locale)
    {:ok, _} = Localize.put_locale(locale)
    :ok
  end

  defp pdf_export_icon(:running), do: "hero-arrow-path"
  defp pdf_export_icon(_status), do: "hero-arrow-down-tray"

  defp pdf_export_label(:running), do: gettext("Preparing PDF")
  defp pdf_export_label(_status), do: gettext("Export to PDF")

  defp cover_error(:too_large),
    do: gettext("File is too large. Maximum size is %{size} MB.", size: PhotoUpload.max_size_mb())

  defp cover_error(:too_many_files), do: gettext("Only one image can be uploaded at a time.")

  defp cover_error(:not_accepted),
    do: gettext("Unsupported file type. Use JPG, PNG, WebP, HEIC, or HEIF.")

  defp cover_error(_), do: gettext("Upload failed. Please try again.")

  defp cover_uploading?(upload) do
    Enum.any?(upload.entries, fn entry ->
      not entry.done? and upload_errors(upload, entry) == []
    end)
  end
end
