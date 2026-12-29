defmodule HamsterTravelWeb.Planning.PhotoGallery do
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Planning
  alias HamsterTravel.Utilities.PhotoUpload
  alias HamsterTravelWeb.Planning.PhotoComponents

  attr :trip, :any, required: true
  attr :current_user, :any, required: true
  attr :can_edit, :boolean, default: false

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> assign(scope: nil, index: 0, errors: [], upload_entity: nil)
     |> allow_upload(:photos,
       accept: PhotoUpload.extensions(),
       max_entries: 10,
       max_file_size: PhotoUpload.max_file_size(),
       auto_upload: true,
       progress: &handle_progress/3
     )}
  end

  @impl true
  def update(assigns, socket) do
    {:ok, socket |> assign(assigns) |> gallery_state()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id} phx-hook="PhotoGallery" data-open={to_string(@scope != nil)}>
      <dialog
        id="trip-photo-dialog"
        class="photo-dialog"
        data-empty={to_string(@photos == [])}
        aria-labelledby="photo-gallery-title"
        phx-mounted={JS.ignore_attributes("open")}
      >
        <div :if={@scope} class="photo-gallery-shell">
          <header class="flex items-start gap-4 px-4 py-3 sm:px-6 sm:py-4">
            <div class="min-w-0 flex-1">
              <h2
                id="photo-gallery-title"
                class="truncate text-base font-semibold text-zinc-900 dark:text-zinc-100"
              >
                {@title}
              </h2>
              <p
                :if={@current}
                class="mt-1 text-xs tabular-nums text-zinc-500 dark:text-zinc-400"
                aria-live="polite"
              >
                {gettext("%{current} of %{total}", current: @index + 1, total: length(@photos))}
              </p>
            </div>
            <button
              type="button"
              class="photo-gallery-control"
              phx-click="close"
              phx-target={@myself}
              aria-label={gettext("Close gallery")}
              data-gallery-close
              autofocus
            >
              <.icon name="hero-x-mark" class="h-5 w-5" />
            </button>
          </header>

          <div :if={@current} class="photo-gallery-stage">
            <div
              class="photo-gallery-image-wrap"
              data-photo-image-wrap
              phx-mounted={JS.ignore_attributes("data-state")}
            >
              <span class="photo-gallery-loading" role="status">{gettext("Loading photo…")}</span>
              <img
                id={"gallery-image-#{@current.id}"}
                src={Planning.photo_url(@current, :display)}
                alt={PhotoComponents.photo_label(@current, @trip)}
                class="photo-gallery-image"
                data-gallery-image
              />
              <p class="photo-gallery-image-error" role="status">
                {gettext("This photo could not be loaded.")}
              </p>
            </div>
            <button
              :if={length(@photos) > 1}
              type="button"
              class="photo-gallery-control photo-gallery-prev"
              phx-click="previous"
              phx-target={@myself}
              aria-label={gettext("Previous photo")}
            >
              <.icon name="hero-chevron-left" class="h-6 w-6" />
            </button>
            <button
              :if={length(@photos) > 1}
              type="button"
              class="photo-gallery-control photo-gallery-next"
              phx-click="next"
              phx-target={@myself}
              aria-label={gettext("Next photo")}
            >
              <.icon name="hero-chevron-right" class="h-6 w-6" />
            </button>
          </div>

          <div
            :if={!@current}
            class="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-16 text-center"
          >
            <.icon name="hero-photo" class="h-10 w-10 text-zinc-500" />
            <p class="text-sm text-zinc-600 dark:text-zinc-300">{gettext("No photos yet")}</p>
            <p
              :if={@scope == :trip and @can_edit and @upload_options == []}
              class="max-w-xs text-sm text-zinc-500 dark:text-zinc-400"
            >
              {gettext("Add an activity, transfer, or hotel to upload photos.")}
            </p>
          </div>

          <footer class="space-y-3 px-4 pb-4 pt-3 sm:px-6">
            <div :if={@current} class="flex items-center gap-3">
              <p
                class={[
                  "min-w-0 flex-1 text-sm text-zinc-700 dark:text-zinc-200",
                  @scope != :trip && "sr-only"
                ]}
                aria-live="polite"
                data-photo-label
              >
                {PhotoComponents.photo_label(@current, @trip)}
              </p>
              <button
                :if={@can_edit}
                type="button"
                class="photo-gallery-control photo-gallery-remove ml-auto shrink-0"
                phx-click="delete"
                phx-target={@myself}
                phx-value-id={@current.id}
                data-confirm={gettext("Remove this photo?")}
                aria-label={gettext("Remove photo")}
              >
                <.icon name="hero-trash" class="h-4 w-4" />
              </button>
            </div>
            <nav
              :if={length(@photos) > 1}
              class="flex justify-center gap-1.5 overflow-x-auto py-1"
              aria-label={gettext("Photos")}
            >
              <button
                :for={{photo, index} <- @thumbnail_window}
                id={"gallery-thumb-#{photo.id}"}
                type="button"
                class={[
                  "h-10 w-10 shrink-0 overflow-hidden rounded-md focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500 dark:focus-visible:outline-white",
                  index == @index &&
                    "ring-2 ring-primary-500 ring-offset-2 ring-offset-white dark:ring-white dark:ring-offset-zinc-950",
                  index != @index && "opacity-50 hover:opacity-100"
                ]}
                phx-click="select"
                phx-target={@myself}
                phx-value-index={index}
                aria-current={index == @index && "true"}
                aria-label={
                  gettext("Photo %{number}: %{entity}",
                    number: index + 1,
                    entity: PhotoComponents.photo_label(photo, @trip)
                  )
                }
              >
                <img
                  src={Planning.photo_url(photo, :thumb)}
                  alt=""
                  class="h-full w-full object-cover"
                  loading="lazy"
                />
              </button>
            </nav>
            <form
              :if={@can_edit and (@scope == :trip or @upload_entity != nil) and @upload_options != []}
              id="entity-photo-upload"
              phx-change="validate"
              phx-submit="validate"
              phx-target={@myself}
              phx-drop-target={@upload_entity && @uploads.photos.ref}
              class={
                @scope != :trip &&
                  "rounded-lg border border-dashed border-zinc-300 p-3 dark:border-zinc-700"
              }
            >
              <label
                :if={@scope == :trip}
                for="photo-upload-entity"
                class="mb-2 block text-sm text-zinc-600 dark:text-zinc-300"
              >
                {gettext("Add photos to")}
              </label>
              <div class="flex flex-wrap items-center gap-3">
                <select
                  :if={@scope == :trip}
                  id="photo-upload-entity"
                  name="upload_entity"
                  phx-change="select_upload_entity"
                  phx-target={@myself}
                  disabled={@uploads.photos.entries != []}
                  class="min-h-11 w-full min-w-0 flex-1 basis-full rounded-md border-zinc-300 bg-white text-sm text-zinc-900 focus:border-primary-500 focus:ring-primary-500 dark:border-zinc-600 dark:bg-zinc-800 dark:text-zinc-100 disabled:opacity-60 sm:min-h-10 sm:w-auto sm:basis-0"
                >
                  <option value="">{gettext("Choose an activity, transfer, or hotel")}</option>
                  <option
                    :for={{label, value} <- @upload_options}
                    value={value}
                    selected={value == @upload_entity_value}
                  >
                    {label}
                  </option>
                </select>
                <label
                  for={@uploads.photos.ref}
                  class={[
                    "inline-flex min-h-11 shrink-0 cursor-pointer items-center gap-2 rounded-md bg-zinc-900 px-3 text-sm font-medium text-white hover:bg-zinc-700 dark:bg-white dark:text-zinc-900 dark:hover:bg-zinc-200 focus-within:ring-2 focus-within:ring-primary-400 sm:min-h-10",
                    @upload_entity == nil && "pointer-events-none opacity-50"
                  ]}
                >
                  <.icon name="hero-plus" class="h-4 w-4" />
                  {gettext("Choose photos")}
                  <.live_file_input
                    upload={@uploads.photos}
                    class="sr-only"
                    disabled={@upload_entity == nil}
                  />
                </label>
              </div>
              <p class="mt-3 text-xs text-zinc-500 dark:text-zinc-400">
                {gettext("JPG, PNG, WebP, HEIC · up to %{size} MB each",
                  size: PhotoUpload.max_size_mb()
                )}
              </p>
              <div
                :for={entry <- @uploads.photos.entries}
                class="mt-3 flex items-center gap-3 text-xs text-zinc-600 dark:text-zinc-300"
              >
                <span class="min-w-0 flex-1 truncate">{entry.client_name}</span>
                <progress
                  value={entry.progress}
                  max="100"
                  class="photo-upload-progress h-1 w-20"
                  aria-label={gettext("Uploading %{name}", name: entry.client_name)}
                />
                <span role="status">{entry.progress}%</span>
                <button
                  type="button"
                  phx-click="cancel"
                  phx-value-ref={entry.ref}
                  phx-target={@myself}
                  class="photo-gallery-control"
                  aria-label={gettext("Cancel upload")}
                ><.icon name="hero-x-mark" class="h-4 w-4" /></button>
              </div>
            </form>
            <p :for={error <- @errors} role="alert" class="text-sm text-rose-600 dark:text-rose-300">
              {PhotoComponents.upload_error(error)}
            </p>
          </footer>
        </div>
      </dialog>
    </div>
    """
  end

  @impl true
  def handle_event("open", %{"type" => type, "entity_id" => id} = params, socket) do
    case Planning.photo_entity(socket.assigns.trip, type, id) do
      {:ok, entity, _key} ->
        {:noreply, open_entity(socket, type, entity, params["photo_id"])}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("open", _params, socket) do
    {:noreply,
     socket
     |> cancel_pending()
     |> assign(scope: :trip, index: 0, errors: [], upload_entity: nil)
     |> gallery_state()}
  end

  def handle_event("close", _params, socket) do
    {:noreply,
     socket
     |> cancel_pending()
     |> assign(scope: nil, errors: [], upload_entity: nil)
     |> gallery_state()}
  end

  def handle_event("select_upload_entity", %{"upload_entity" => value}, socket)
      when is_binary(value) do
    if socket.assigns.can_edit and socket.assigns.scope == :trip and
         socket.assigns.uploads.photos.entries == [] do
      entity =
        with [type, id] <- String.split(value, ":", parts: 2),
             {:ok, entity, _key} <- Planning.photo_entity(socket.assigns.trip, type, id) do
          {type, entity.id}
        else
          _ -> nil
        end

      {:noreply, socket |> assign(upload_entity: entity, errors: []) |> gallery_state()}
    else
      {:noreply, socket}
    end
  end

  def handle_event("select_upload_entity", _params, socket), do: {:noreply, socket}

  def handle_event("next", _params, socket), do: move(socket, 1)
  def handle_event("previous", _params, socket), do: move(socket, -1)

  def handle_event("select", %{"index" => index}, socket) do
    case Integer.parse(index) do
      {index, ""} -> {:noreply, socket |> assign(index: max(0, index)) |> gallery_state()}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :photos, ref)}
  end

  def handle_event("validate", _params, socket) do
    upload = socket.assigns.uploads.photos
    errors = upload_errors(upload) ++ Enum.flat_map(upload.entries, &upload_errors(upload, &1))

    socket =
      Enum.reduce(upload.entries, socket, fn entry, acc ->
        if upload_errors(upload, entry) == [],
          do: acc,
          else: cancel_upload(acc, :photos, entry.ref)
      end)

    if socket.assigns.upload_entity do
      {:noreply, assign(socket, errors: Enum.uniq(errors))}
    else
      {:noreply, socket |> cancel_pending() |> assign(errors: [:entity_required])}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case Planning.delete_photo(socket.assigns.trip, socket.assigns.current_user, id) do
      {:ok, _} -> {:noreply, refresh(socket)}
      _ -> {:noreply, assign(socket, errors: [:delete_failed])}
    end
  end

  defp handle_progress(:photos, entry, socket) do
    errors = upload_errors(socket.assigns.uploads.photos, entry)

    cond do
      errors != [] ->
        {:noreply, socket |> cancel_upload(:photos, entry.ref) |> assign(errors: errors)}

      entry.done? and is_tuple(socket.assigns.upload_entity) ->
        {type, id} = socket.assigns.upload_entity

        result =
          consume_uploaded_entry(socket, entry, fn %{path: path} ->
            upload = %Plug.Upload{
              path: path,
              filename: entry.client_name,
              content_type: entry.client_type
            }

            {:ok,
             Planning.add_photo(
               socket.assigns.trip,
               socket.assigns.current_user,
               type,
               id,
               upload
             )}
          end)

        case result do
          {:ok, photo} ->
            socket = refresh(socket)
            index = Enum.find_index(socket.assigns.photos, &(&1.id == photo.id)) || 0
            {:noreply, socket |> assign(index: index) |> gallery_state()}

          _ ->
            {:noreply, assign(socket, errors: [:upload_failed])}
        end

      true ->
        {:noreply, socket}
    end
  end

  defp refresh(socket) do
    trip = %{socket.assigns.trip | photos: Planning.list_photos(socket.assigns.trip)}
    socket |> assign(trip: trip) |> gallery_state()
  end

  defp open_entity(socket, type, entity, photo_id) do
    socket =
      socket
      |> cancel_pending()
      |> assign(scope: {type, entity.id}, upload_entity: {type, entity.id}, index: 0, errors: [])
      |> gallery_state()

    index = Enum.find_index(socket.assigns.photos, &(&1.id == photo_id)) || 0
    socket |> assign(index: index) |> gallery_state()
  end

  defp upload_state(socket) do
    upload_options =
      for {type, entities} <- [
            {"transfer", socket.assigns.trip.transfers},
            {"accommodation", socket.assigns.trip.accommodations},
            {"activity", socket.assigns.trip.activities}
          ],
          entity <- entities do
        {PhotoComponents.entity_label(type, entity), "#{type}:#{entity.id}"}
      end

    upload_entity_value =
      case socket.assigns.upload_entity do
        {type, id} -> "#{type}:#{id}"
        nil -> ""
      end

    socket =
      if upload_entity_value != "" and
           not Enum.any?(upload_options, &(elem(&1, 1) == upload_entity_value)) do
        socket |> cancel_pending() |> assign(upload_entity: nil)
      else
        socket
      end

    assign(socket,
      upload_options: upload_options,
      upload_entity_value: if(socket.assigns.upload_entity, do: upload_entity_value, else: "")
    )
  end

  defp gallery_state(socket) do
    socket = upload_state(socket)
    %{scope: scope, trip: trip, index: index} = socket.assigns

    {photos, title} =
      case scope do
        :trip ->
          {trip.photos, gettext("Trip photos")}

        {type, id} ->
          entities =
            Map.fetch!(
              trip,
              %{
                "activity" => :activities,
                "transfer" => :transfers,
                "accommodation" => :accommodations
              }[type]
            )

          entity = Enum.find(entities, &(&1.id == id))

          title =
            if entity, do: PhotoComponents.entity_label(type, entity), else: gettext("Photos")

          {Planning.entity_photos(trip.photos, type, id), title}

        nil ->
          {[], gettext("Photos")}
      end

    index = min(index, max(length(photos) - 1, 0))
    start = min(max(index - 3, 0), max(length(photos) - 7, 0))
    window = photos |> Enum.with_index() |> Enum.slice(start, 7)

    assign(socket,
      photos: photos,
      title: title,
      index: index,
      current: Enum.at(photos, index),
      thumbnail_window: window
    )
  end

  defp move(socket, direction) do
    total = length(socket.assigns.photos)
    index = if total > 0, do: Integer.mod(socket.assigns.index + direction, total), else: 0
    {:noreply, socket |> assign(index: index) |> gallery_state()}
  end

  defp cancel_pending(socket) do
    Enum.reduce(
      socket.assigns.uploads.photos.entries,
      socket,
      &cancel_upload(&2, :photos, &1.ref)
    )
  end
end
