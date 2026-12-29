defmodule HamsterTravelWeb.Planning.PhotoComponents do
  use HamsterTravelWeb, :html

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning
  alias HamsterTravel.Utilities.PhotoUpload

  def photo_drop_hint(assigns) do
    ~H"""
    <span class="photo-drop-hint" aria-hidden="true">
      <.icon name="hero-photo" class="h-5 w-5 shrink-0" />
      {gettext("Drop photos here")}
    </span>
    """
  end

  attr :entity, :any, required: true
  attr :type, :string, required: true
  attr :disabled, :boolean, default: false

  def photo_upload_button(assigns) do
    assigns = assign(assigns, :label, entity_label(assigns.type, assigns.entity))

    ~H"""
    <button
      type="button"
      class="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-md text-slate-500 hover:text-zinc-900 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500 disabled:cursor-default disabled:opacity-50 dark:text-slate-400 dark:hover:text-zinc-100"
      data-photo-upload-button
      phx-click="open"
      phx-target="#trip-photo-gallery"
      phx-value-type={@type}
      phx-value-entity_id={@entity.id}
      disabled={@disabled}
      aria-label={gettext("Add photos to %{entity}", entity: @label)}
      title={gettext("Add photos")}
      aria-haspopup="dialog"
      aria-controls="trip-photo-dialog"
    ><.icon name="hero-photo" class="h-4 w-4" /></button>
    """
  end

  attr :trip, :any, required: true
  attr :entity, :any, required: true
  attr :type, :string, required: true

  def photo_strip(assigns) do
    photos = Planning.entity_photos(assigns.trip.photos, assigns.type, assigns.entity.id)
    assigns = assign(assigns, photos: photos, label: entity_label(assigns.type, assigns.entity))

    ~H"""
    <div
      :if={@photos != []}
      class="flex items-center gap-1.5 pt-1"
      data-photo-strip={"#{@type}-#{@entity.id}"}
    >
      <button
        :for={photo <- Enum.take(@photos, 4)}
        type="button"
        class="h-10 w-10 shrink-0 overflow-hidden rounded-md bg-zinc-100 transition-opacity hover:opacity-80 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500 dark:bg-zinc-700"
        phx-click="open"
        phx-target="#trip-photo-gallery"
        phx-value-type={@type}
        phx-value-entity_id={@entity.id}
        phx-value-photo_id={photo.id}
        aria-label={gettext("View photo for %{entity}", entity: @label)}
      >
        <img
          src={Planning.photo_url(photo, :thumb)}
          alt={@label}
          loading="lazy"
          class="h-full w-full object-cover"
        />
      </button>
      <button
        :if={length(@photos) > 4}
        type="button"
        class="h-10 min-w-10 rounded-md bg-zinc-100 px-2 text-xs font-medium text-zinc-600 hover:bg-zinc-200 focus-visible:outline-2 focus-visible:outline-primary-500 dark:bg-zinc-700 dark:text-zinc-200"
        phx-click="open"
        phx-target="#trip-photo-gallery"
        phx-value-type={@type}
        phx-value-entity_id={@entity.id}
        aria-label={gettext("View all photos for %{entity}", entity: @label)}
      >
        +{length(@photos) - 4}
      </button>
    </div>
    """
  end

  def entity_label("activity", entity), do: gettext("Activity · %{name}", name: entity.name)
  def entity_label("accommodation", entity), do: gettext("Hotel · %{name}", name: entity.name)

  def entity_label("transfer", entity) do
    route = "#{Geo.city_name(entity.departure_city)} → #{Geo.city_name(entity.arrival_city)}"
    details = Enum.reject([entity.carrier, entity.vessel_number], &(&1 in [nil, ""]))
    name = Enum.join([route | details], " · ")
    gettext("Transfer · %{name}", name: name)
  end

  def photo_label(photo, trip) do
    cond do
      photo.activity_id ->
        label_for(trip.activities, photo.activity_id, "activity")

      photo.transfer_id ->
        label_for(trip.transfers, photo.transfer_id, "transfer")

      photo.accommodation_id ->
        label_for(trip.accommodations, photo.accommodation_id, "accommodation")
    end
  end

  @spec upload_error(term()) :: String.t()
  def upload_error(:too_large),
    do: gettext("File is too large. Maximum size is %{size} MB.", size: PhotoUpload.max_size_mb())

  def upload_error(:too_many_files), do: gettext("Choose up to 10 photos at a time.")

  def upload_error(:not_accepted),
    do: gettext("Unsupported file type. Use JPG, PNG, WebP, HEIC, or HEIF.")

  def upload_error(:delete_failed), do: gettext("Could not remove this photo. Please try again.")

  def upload_error(:entity_required),
    do: gettext("Choose an activity, transfer, or hotel before adding photos.")

  def upload_error(_), do: gettext("Upload failed. Please try again.")

  defp label_for(entities, id, type) do
    case Enum.find(entities, &(&1.id == id)) do
      nil -> gettext("Photo")
      entity -> entity_label(type, entity)
    end
  end
end
