defmodule HamsterTravelWeb.Planning.Transfer do
  @moduledoc """
  Live component responsible for showing and editing transfers
  """
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.Geo

  import HamsterTravelWeb.Planning.PhotoComponents,
    only: [photo_drop_hint: 1, photo_strip: 1, photo_upload_button: 1]

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.{Transfer, Trip}
  alias HamsterTravelWeb.Cldr, as: Formatters

  import HamsterTravelWeb.Icons.{Airplane, Bus, Car, Ship, Taxi, Train}
  import PetalComponents.Tooltip, only: [tooltip: 1]

  attr :currency_options, :list, required: true
  attr(:transfer, Transfer, required: true)
  attr(:trip, Trip, required: true)
  attr(:current_user, HamsterTravel.Accounts.User, default: nil)
  attr(:display_currency, :string, required: true)
  attr(:can_edit, :boolean, default: false)
  attr(:edit, :boolean, default: false)

  def render(%{edit: true} = assigns) do
    ~H"""
    <div>
      <.live_component
        module={HamsterTravelWeb.Planning.TransferForm}
        id={"transfer-form-#{@transfer.id}"}
        transfer={@transfer}
        trip={@trip}
        currency_options={@currency_options}
        current_user={@current_user}
        action={:edit}
        can_edit={@can_edit}
        on_finish={fn -> send(self(), :close_form) end}
      />
    </div>
    """
  end

  def render(%{edit: false} = assigns) do
    ~H"""
    <div
      class={[
        "flex flex-col gap-y-1 rounded-sm p-0 transition-colors duration-200 sm:p-1",
        @can_edit &&
          "draggable-transfer cursor-grab hover:bg-gray-50 dark:hover:bg-gray-800 active:cursor-grabbing"
      ]}
      data-transfer-id={@transfer.id}
      data-photo-drop-type={@can_edit && "transfer"}
      data-photo-drop-id={@can_edit && @transfer.id}
    >
      <.photo_drop_hint :if={@can_edit} />
      <div class="flex items-start gap-2 text-sm">
        <span class="shrink-0"><.transfer_icon type={@transfer.transport_mode} /></span>
        <div class="flex min-w-0 flex-wrap items-baseline gap-x-1.5 wrap-anywhere">
          <span :if={@transfer.vessel_number} class="font-medium">{@transfer.vessel_number}</span>
          <span :if={@transfer.carrier} class="text-gray-600 dark:text-gray-400">{@transfer.carrier}</span>
        </div>
        <.money_display
          :if={@transfer.expense}
          money={@transfer.expense.price}
          display_currency={@display_currency}
          class="ml-auto shrink-0"
        />
        <.edit_delete_buttons
          :if={@can_edit}
          class={is_nil(@transfer.expense) && "ml-auto"}
          edit_target={@myself}
          delete_target={@myself}
          delete_confirm={gettext("Are you sure you want to delete this transfer from your trip?")}
        >
          <:before_edit>
            <.photo_upload_button type="transfer" entity={@transfer} />
          </:before_edit>
        </.edit_delete_buttons>
      </div>
      <div class="grid grid-cols-[auto_minmax(0,1fr)] text-base">
        <div class="pr-3 pb-0.5 border-r border-gray-300 dark:border-gray-600 font-medium tabular-nums whitespace-nowrap">
          {Formatters.format_time(@transfer.departure_time)}
        </div>
        <div class="pl-3 pb-0.5 min-w-0 wrap-anywhere" data-transfer-endpoint="departure">
          <.endpoint
            id={"transfer-#{@transfer.id}-departure-station"}
            mode={@transfer.transport_mode}
            city={Geo.city_name(@transfer.departure_city)}
            station={@transfer.departure_station}
          />
        </div>
        <div class="pr-3 border-r border-gray-300 dark:border-gray-600 font-medium tabular-nums whitespace-nowrap">
          {Formatters.format_time(@transfer.arrival_time)}
        </div>
        <div class="pl-3 min-w-0 wrap-anywhere" data-transfer-endpoint="arrival">
          <.endpoint
            id={"transfer-#{@transfer.id}-arrival-station"}
            mode={@transfer.transport_mode}
            city={Geo.city_name(@transfer.arrival_city)}
            station={@transfer.arrival_station}
          />
        </div>
      </div>

      <div :if={formatted_text_present?(@transfer.note)} class="text-gray-600 dark:text-gray-400">
        <.formatted_text text={@transfer.note} class="[&_p]:leading-snug [&_p:last-child]:mb-0" />
      </div>
      <.photo_strip trip={@trip} entity={@transfer} type="transfer" />
      <.live_component
        :if={@can_edit}
        module={HamsterTravelWeb.Planning.PhotoUpload}
        id={"#{@id}-photo-upload"}
        trip={@trip}
        current_user={@current_user}
        type="transfer"
        entity_id={@transfer.id}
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
      send(self(), {:open_form, "edit", "transfer", socket.assigns.transfer.id})
      {:noreply, socket}
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end

  def handle_event("delete", _, socket) do
    if socket.assigns.can_edit do
      case Planning.delete_transfer(socket.assigns.transfer) do
        {:ok, _transfer} ->
          {:noreply, socket}

        {:error, _changeset} ->
          {:noreply,
           socket
           |> put_flash(:error, gettext("Failed to delete transfer"))}
      end
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end

  def transfer_icon(%{type: "flight"} = assigns) do
    ~H"""
    <.airplane />
    """
  end

  def transfer_icon(%{type: "car"} = assigns) do
    ~H"""
    <.car />
    """
  end

  def transfer_icon(%{type: "taxi"} = assigns) do
    ~H"""
    <.taxi />
    """
  end

  def transfer_icon(%{type: "bus"} = assigns) do
    ~H"""
    <.bus />
    """
  end

  def transfer_icon(%{type: "train"} = assigns) do
    ~H"""
    <.train />
    """
  end

  def transfer_icon(%{type: "boat"} = assigns) do
    ~H"""
    <.ship />
    """
  end

  attr :id, :string, required: true
  attr :mode, :string, required: true
  attr :city, :string, required: true
  attr :station, :string, default: nil

  defp endpoint(%{station: station} = assigns)
       when is_binary(station) and station != "" do
    assigns =
      assign(assigns, :airport_code, if(assigns.mode == "flight", do: airport_code(station)))

    ~H"""
    <.tooltip
      id={@id}
      label={@station}
      class="block"
      content_class="left-0 translate-x-0 max-w-full"
      arrow={false}
    >
      <button
        type="button"
        aria-describedby={@id}
        class="inline-flex max-w-full flex-wrap items-baseline gap-x-1.5 cursor-help rounded-sm text-left focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary-500"
      >
        <span data-transfer-city>
          {@city}
        </span>
        <span
          :if={@airport_code}
          data-airport-code
          class="text-xs text-gray-600 dark:text-gray-400"
        >
          {@airport_code}
        </span>
      </button>
    </.tooltip>
    """
  end

  defp endpoint(assigns) do
    ~H"""
    {@city}
    """
  end

  defp airport_code(station) do
    case Regex.run(~r/^([A-Z]{3,4}) — /, station, capture: :all_but_first) do
      [code] -> code
      _ -> nil
    end
  end
end
