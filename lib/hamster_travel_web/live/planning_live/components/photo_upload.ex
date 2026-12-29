defmodule HamsterTravelWeb.Planning.PhotoUpload do
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Planning
  alias HamsterTravel.Utilities.PhotoUpload, as: UploadLimits
  alias HamsterTravelWeb.Planning.PhotoComponents

  @impl true
  def update(assigns, socket) do
    socket = assign(socket, assigns)

    if socket.assigns[:upload_name] do
      {:ok, socket}
    else
      name = "photos-#{assigns.id}"

      {:ok,
       socket
       |> assign(upload_name: name)
       |> allow_upload(name,
         accept: UploadLimits.extensions(),
         max_entries: 10,
         max_file_size: UploadLimits.max_file_size(),
         auto_upload: true,
         progress: &handle_progress/3
       )}
    end
  end

  attr :trip, :any, required: true
  attr :current_user, :any, required: true
  attr :type, :string, required: true
  attr :entity_id, :integer, required: true
  attr :can_edit, :boolean, default: false

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :upload, Map.fetch!(assigns.uploads, assigns.upload_name))

    ~H"""
    <div
      id={@id}
      data-photo-uploader
      class={[@upload.entries == [] && "hidden", "w-full min-w-0"]}
    >
      <form
        id={"#{@id}-form"}
        phx-change="validate"
        phx-submit="validate"
        phx-target={@myself}
        hidden
      >
        <.live_file_input upload={@upload} disabled={!@can_edit} />
      </form>
      <div
        :for={entry <- @upload.entries}
        class="flex min-w-0 items-center gap-2 text-xs text-zinc-600 dark:text-zinc-300"
      >
        <span class="min-w-0 flex-1 truncate" title={entry.client_name}>{entry.client_name}</span>
        <progress
          value={entry.progress}
          max="100"
          class="photo-upload-progress h-1 w-16 shrink-0"
          aria-label={gettext("Uploading %{name}", name: entry.client_name)}
        />
        <span class="w-8 shrink-0 text-right tabular-nums" aria-hidden="true">{entry.progress}%</span>
        <button
          type="button"
          phx-click="cancel"
          phx-value-ref={entry.ref}
          phx-target={@myself}
          class="inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-md text-zinc-500 hover:bg-zinc-100 focus-visible:outline-2 focus-visible:outline-primary-500 dark:text-zinc-400 dark:hover:bg-zinc-700 sm:h-8 sm:w-8"
          aria-label={gettext("Cancel upload")}
        ><.icon name="hero-x-mark" class="h-4 w-4" /></button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_event("validate", _params, socket) do
    upload = Map.fetch!(socket.assigns.uploads, socket.assigns.upload_name)
    errors = upload_errors(upload)
    all_errors = errors ++ Enum.flat_map(upload.entries, &upload_errors(upload, &1))

    socket =
      Enum.reduce(upload.entries, socket, fn entry, acc ->
        entry_errors = upload_errors(upload, entry)

        if errors != [] or entry_errors != [] do
          cancel_upload(acc, socket.assigns.upload_name, entry.ref)
        else
          acc
        end
      end)

    {:noreply, if(all_errors == [], do: socket, else: notify_errors(socket, all_errors))}
  end

  def handle_event("cancel", %{"ref" => ref}, socket) do
    upload = Map.fetch!(socket.assigns.uploads, socket.assigns.upload_name)

    socket =
      if Enum.any?(upload.entries, &(&1.ref == ref)),
        do: cancel_upload(socket, socket.assigns.upload_name, ref),
        else: socket

    {:noreply, socket}
  end

  defp handle_progress(name, entry, socket) do
    errors = upload_errors(Map.fetch!(socket.assigns.uploads, name), entry)

    cond do
      errors != [] ->
        {:noreply, socket |> cancel_upload(name, entry.ref) |> notify_errors(errors)}

      entry.done? ->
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
               socket.assigns.type,
               socket.assigns.entity_id,
               upload
             )}
          end)

        socket =
          if match?({:ok, _}, result), do: socket, else: notify_errors(socket, [:upload_failed])

        {:noreply, socket}

      true ->
        {:noreply, socket}
    end
  end

  defp notify_errors(socket, errors) do
    message = errors |> Enum.uniq() |> Enum.map_join(" ", &PhotoComponents.upload_error/1)
    send(self(), {:photo_upload_error, message})
    socket
  end
end
