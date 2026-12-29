defmodule HamsterTravelWeb.Planning.Accommodation do
  @moduledoc """
  Live component responsible for showing and editing accommodations
  """
  use HamsterTravelWeb, :live_component

  import HamsterTravelWeb.Planning.PhotoComponents,
    only: [photo_drop_hint: 1, photo_strip: 1, photo_upload_button: 1]

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.Accommodation

  attr :currency_options, :list, required: true
  attr :id, :string, required: true
  attr :trip, HamsterTravel.Planning.Trip, required: true
  attr :accommodation, HamsterTravel.Planning.Accommodation, required: true
  attr :display_currency, :string, required: true
  attr(:current_user, HamsterTravel.Accounts.User, default: nil)
  attr :can_edit, :boolean, default: false
  attr :edit, :boolean, default: false

  def render(%{edit: true} = assigns) do
    ~H"""
    <div>
      <.live_component
        module={HamsterTravelWeb.Planning.AccommodationForm}
        id={@id}
        accommodation={@accommodation}
        trip={@trip}
        currency_options={@currency_options}
        day_index={@accommodation.start_day}
        action={:edit}
        can_edit={@can_edit}
        on_finish={fn -> send(self(), :close_form) end}
      />
    </div>
    """
  end

  def render(%{edit: false} = assigns) do
    assigns = assign(assigns, :price, Accommodation.price_per_night(assigns.accommodation))

    ~H"""
    <div
      class="flex flex-col gap-y-2 p-0 sm:p-2"
      data-photo-drop-type={@can_edit && "accommodation"}
      data-photo-drop-id={@can_edit && @accommodation.id}
    >
      <.photo_drop_hint :if={@can_edit} />
      <div class="flex items-center justify-between gap-3">
        <div class="min-w-0 flex-1">
          <h2 class="text-md font-bold leading-tight wrap-break-word">
            {@accommodation.name}
          </h2>
        </div>
        <.edit_delete_buttons
          :if={@can_edit}
          edit_target={@myself}
          delete_target={@myself}
          delete_confirm={
            gettext("Are you sure you want to delete %{accommodation_name} from your trip?",
              accommodation_name: @accommodation.name
            )
          }
        >
          <:before_edit>
            <.photo_upload_button type="accommodation" entity={@accommodation} />
          </:before_edit>
        </.edit_delete_buttons>
      </div>

      <div class="text-left">
        <.money_display
          :if={@price}
          money={@price}
          display_currency={@display_currency}
          class="inline-flex text-sm font-normal"
        >
          <:suffix>&nbsp;/&nbsp;{gettext("night")}</:suffix>
        </.money_display>
      </div>

      <div class="grow space-y-2 text-sm text-slate-600 dark:text-slate-400">
        <div :if={@accommodation.link}>
          <.external_link link={@accommodation.link} />
        </div>

        <div
          :if={@accommodation.location && @accommodation.location.address}
          class="flex items-start gap-2"
        >
          <.icon name="hero-map-pin" class="w-4 h-4 mt-0.5 text-slate-400" />
          <span class="leading-snug">
            {@accommodation.location.address}
          </span>
        </div>
      </div>

      <.note :if={formatted_text_present?(@accommodation.note)}>
        <.formatted_text text={@accommodation.note} />
      </.note>
      <.photo_strip trip={@trip} entity={@accommodation} type="accommodation" />
      <.live_component
        :if={@can_edit}
        module={HamsterTravelWeb.Planning.PhotoUpload}
        id={"#{@id}-photo-upload"}
        trip={@trip}
        current_user={@current_user}
        type="accommodation"
        entity_id={@accommodation.id}
        can_edit={@can_edit}
      />
    </div>
    """
  end

  def mount(socket) do
    socket =
      socket
      |> assign(edit: false)

    {:ok, socket}
  end

  def handle_event("edit", _, socket) do
    if socket.assigns.can_edit do
      send(
        self(),
        {:open_form, "edit", "accommodation", socket.assigns.accommodation.id, socket.assigns.id}
      )

      {:noreply, socket}
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end

  def handle_event("delete", _, socket) do
    if socket.assigns.can_edit do
      case Planning.delete_accommodation(socket.assigns.accommodation) do
        {:ok, _accommodation} ->
          {:noreply, socket}

        {:error, _changeset} ->
          {:noreply,
           socket
           |> put_flash(:error, gettext("Failed to delete accommodation"))}
      end
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end
end
