defmodule HamsterTravelWeb.Planning.MapExportDialog do
  @moduledoc false
  use HamsterTravelWeb, :html

  attr :export, :map, required: true
  attr :format, :string, required: true

  def content(assigns) do
    ~H"""
    <section id="map-export-content" aria-labelledby="map-export-modal-title" class="space-y-5">
      <h2 id="map-export-modal-title" class="text-xl font-semibold">{gettext("Export map")}</h2>
      <div
        class="flex flex-wrap gap-1 rounded-lg bg-gray-100 p-1 dark:bg-gray-800"
        role="group"
        aria-label={gettext("Map app")}
      >
        <button
          :for={{format, label} <- [{"organic-maps", "Organic Maps"}, {"google-maps", "Google Maps"}]}
          type="button"
          phx-click="map_export_format"
          phx-value-format={format}
          aria-pressed={to_string(@format == format)}
          class={[
            "flex-1 rounded-md px-3 py-2 text-sm font-medium focus-visible:outline focus-visible:outline-2 focus-visible:outline-primary-500",
            @format == format &&
              "bg-white text-primary-600 shadow-sm dark:bg-gray-700 dark:text-primary-300",
            @format != format && "text-gray-600 dark:text-gray-400"
          ]}
        >{label}</button>
      </div>
      <div class="space-y-2 text-sm">
        <p class="font-medium">
          {ngettext(
            "%{count} place with coordinates",
            "%{count} places with coordinates",
            length(@export.entries)
          )}
        </p>
        <p id="map-export-modal-description" class="text-gray-600 dark:text-gray-400">
          {gettext("Daily activities, bookmarks, hotels and destination stations.")}
        </p>
        <details
          :if={@export.missing != []}
          id="map-export-missing"
          class="rounded-md bg-amber-50 p-3 text-amber-900 dark:bg-amber-950 dark:text-amber-200"
        >
          <summary class="cursor-pointer font-medium">
            {ngettext(
              "%{count} place excluded: coordinates missing",
              "%{count} places excluded: coordinates missing",
              length(@export.missing)
            )}
          </summary>
          <ul class="mt-2 max-h-36 list-disc overflow-y-auto pl-5">
            <li :for={place <- @export.missing}>{place.name} · {place.group}</li>
          </ul>
        </details>
      </div>
      <div
        :if={@format == "organic-maps"}
        id="organic-maps-instructions"
        class="space-y-3 text-sm leading-6"
      >
        <p>
          {gettext(
            "One bookmark list named after this trip. Activities are colored by day; bookmarks are orange, hotels pink and stations gray-blue."
          )}
        </p>
        <ol class="list-decimal space-y-1 pl-5">
          <li>{gettext("Download the KMZ file on your iPhone.")}</li>
          <li>{gettext("In Files, share it and choose Organic Maps.")}</li>
          <li>
            {gettext("After the trip, delete the trip list in Organic Maps to remove all its pins.")}
          </li>
        </ol>
        <p class="text-gray-600 dark:text-gray-400">
          {gettext("For an updated export, delete the previous list before importing again.")}
        </p>
      </div>
      <div
        :if={@format == "google-maps"}
        id="google-maps-instructions"
        class="space-y-3 text-sm leading-6"
      >
        <ol class="list-decimal space-y-1 pl-5">
          <li>
            {gettext("Download and unzip the files. On a computer, create a map in Google My Maps.")}
          </li>
          <li>
            {gettext(
              "Import each CSV into a layer. Select Latitude and Longitude for positions, and Name for titles."
            )}
          </li>
          <li>
            {gettext("Style each layer by Group to color activities by day and other pins by type.")}
          </li>
          <li>{gettext("On iPhone, open Google Maps → You → Maps using the same account.")}</li>
        </ol>
        <a
          href="https://www.google.com/mymaps"
          target="_blank"
          rel="noopener noreferrer"
          class="text-primary-600 underline dark:text-primary-300"
        >{gettext("Open Google My Maps")}</a>
        <p class="text-gray-600 dark:text-gray-400">
          {gettext(
            "Delete the whole map in My Maps after the trip. The ZIP includes import instructions and a list of places missing coordinates."
          )}
        </p>
      </div>
      <div class="flex flex-wrap justify-end gap-3">
        <.button color="secondary" phx-click="close_map_export">{gettext("Close")}</.button>
        <.button :if={@export.entries == []} disabled>{gettext("Download")}</.button>
        <.button
          :if={@export.entries != []}
          id="download-map-export"
          link_type="a"
          to={~p"/trips/#{@export.slug}/export-map/#{@format}"}
        >
          {if @format == "organic-maps", do: gettext("Download KMZ"), else: gettext("Download ZIP")}
        </.button>
      </div>
    </section>
    """
  end
end
