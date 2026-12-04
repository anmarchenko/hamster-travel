defmodule HamsterTravelWeb.Planning.ActivityNew do
  @moduledoc """
  Button to add a new activity.
  """
  use HamsterTravelWeb, :live_component

  attr :currency_options, :list, required: true
  attr :trip, HamsterTravel.Planning.Trip, required: true
  attr :day_index, :integer, required: true
  attr :edit, :boolean, default: false
  attr :class, :string, default: nil
  attr :can_edit, :boolean, default: false
  attr :position, :integer, default: nil

  def render(%{edit: true} = assigns) do
    ~H"""
    <div class={@class} id={@id}>
      <.live_component
        module={HamsterTravelWeb.Planning.ActivityForm}
        id={"activity-form-new-#{@id}"}
        trip={@trip}
        currency_options={@currency_options}
        day_index={@day_index}
        action={:new}
        can_edit={@can_edit}
        position={@position}
        on_finish={fn -> send(self(), {:finish_adding, "activity"}) end}
      />
    </div>
    """
  end

  def render(assigns) do
    ~H"""
    <div class={@class} id={@id}>
      <a
        :if={@can_edit}
        href="#"
        phx-click="add_activity"
        phx-target={@myself}
        class="inline-flex py-0.5 text-sm font-normal text-zinc-400 transition-colors hover:text-primary-600 focus-visible:text-primary-600 focus-visible:outline-hidden dark:text-zinc-500 dark:hover:text-primary-300 dark:focus-visible:text-primary-300"
      >
        <.inline class="gap-1.5">
          <.icon name="hero-plus-solid" class="h-4 w-4" />
          {gettext("Add activity")}
        </.inline>
      </a>
    </div>
    """
  end

  def update(assigns, socket) do
    {:ok, assign(socket, assigns)}
  end

  def handle_event("add_activity", _, socket) do
    if socket.assigns.can_edit do
      send(self(), {:start_adding, "activity", socket.assigns.id})
      {:noreply, socket}
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end
end
