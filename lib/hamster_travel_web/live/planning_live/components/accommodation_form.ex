defmodule HamsterTravelWeb.Planning.AccommodationForm do
  @moduledoc """
  Accommodation create/edit form.
  """

  use HamsterTravelWeb, :live_component

  alias HamsterTravel.{Places, Planning}
  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravel.Planning.Location

  alias HamsterTravelWeb.{FormSubmission, LocationInput}
  alias HamsterTravelWeb.Planning.{DayRangeSelect, ExpenseForm}

  attr :currency_options, :list, required: true
  attr :action, :atom, required: true
  attr :trip, HamsterTravel.Planning.Trip, required: true
  attr :day_index, :integer, required: true
  attr :on_finish, :fun, required: true
  attr :can_edit, :boolean, default: false

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id={"accommodation-place-details-#{@id}"}
      phx-hook="PlaceDetails"
      data-place-form="accommodation"
    >
      <.form
        id={"accommodation-form-#{@id}"}
        for={@form}
        as={:accommodation}
        phx-target={@myself}
        phx-submit="form_submit"
        phx-change="form_changed"
        phx-mounted={JS.focus_first(to: "#accommodation-form-#{@id}")}
        class="space-y-4"
      >
        <.live_component
          module={LocationInput}
          id={"accommodation-name-location-#{@id}"}
          field={@form[:name]}
          mode={:place}
          form_name="accommodation"
          purpose={:accommodation}
          bias={@location_bias}
          country_codes={@location_country_codes}
          city={@location_city}
          search_enabled={@can_edit}
          on_select={fn selection -> send_update(@myself, location_selected: selection) end}
          label={gettext("Name")}
          placeholder={gettext("Hotel name")}
        />

        <.live_component
          id={"day-range-#{@id}"}
          module={DayRangeSelect}
          start_day_field={@form[:start_day]}
          end_day_field={@form[:end_day]}
          label={gettext("Date range")}
          duration={@trip.duration}
          start_date={@trip.start_date}
        />

        <.inputs_for :let={expense_form} field={@form[:expense]}>
          <.money_input
            id={"accommodation-expense-price-#{@id}"}
            field={expense_form[:price]}
            label={gettext("Price")}
            default_currency={@trip.currency}
            currency_options={@currency_options}
            blank_zero={@action == :new}
          />
        </.inputs_for>

        <.field
          field={@form[:link]}
          type="url"
          label={gettext("Link")}
          placeholder={gettext("Website link")}
        />

        <.live_component
          module={LocationInput}
          id={"accommodation-address-location-#{@id}"}
          field={@location_form[:address]}
          mode={:address}
          form_name="accommodation"
          purpose={:accommodation}
          bias={@location_bias}
          country_codes={@location_country_codes}
          city={@location_city}
          search_enabled={@can_edit}
          on_select={fn selection -> send_update(@myself, location_selected: selection) end}
          label={gettext("Address")}
          placeholder={gettext("Street address")}
        />

        <p :if={@details_loading} role="status" class="text-sm text-zinc-500 dark:text-zinc-400">
          {gettext("Loading place details…")}
        </p>
        <.formatted_text_area
          field={@form[:note]}
          label={gettext("Note")}
          placeholder={gettext("Additional notes or details")}
        />

        <div class="flex justify-between mt-2">
          <.button color="light" type="button" phx-click="cancel" phx-target={@myself}>
            {gettext("Cancel")}
          </.button>
          <.button
            color="primary"
            size="xs"
            type="submit"
            disabled={@submitting || @details_loading}
            phx-disable-with={gettext("Save")}
          >
            {gettext("Save")}
          </.button>
        </div>
      </.form>
    </div>
    """
  end

  @impl true
  def update(%{location_selected: selection}, socket) do
    if socket.assigns.can_edit do
      %{suggestion: suggestion, mode: mode, params: params} = selection

      params = if mode == :place, do: Map.put(params, "name", suggestion.name), else: params

      location =
        Map.put(PlaceSuggestion.location_attrs(suggestion, mode), "address", suggestion.address)

      params = Map.put(params, "location", location)

      socket =
        socket
        |> cancel_async(:place_details)
        |> assign(selected_location: location, details_loading: false)

      socket = change_form(socket, params)

      socket =
        if mode == :place && blank?(socket.assigns.form[:link].value) &&
             is_binary(suggestion.provider_id) do
          identity = socket.assigns.form_identity
          language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

          socket
          |> assign(:details_loading, true)
          |> start_async(:place_details, fn ->
            {identity, suggestion,
             Places.place_details(suggestion, language: language, introduction: false)}
          end)
        else
          socket
        end

      {:ok, socket}
    else
      {:ok, socket}
    end
  end

  def update(assigns, socket) do
    identity = {assigns.action, assigns[:accommodation] && assigns.accommodation.id, assigns.id}
    initialize? = socket.assigns[:form_identity] != identity

    socket =
      socket
      |> assign(assigns)
      |> assign(:form_identity, identity)
      |> assign_new(:selected_location, fn -> nil end)
      |> assign_new(:details_loading, fn -> false end)
      |> FormSubmission.init()

    socket =
      if initialize? do
        socket
        |> cancel_async(:place_details)
        |> assign(selected_location: nil, details_loading: false)
        |> change_form(%{})
      else
        assign_context(socket)
      end

    {:ok, socket}
  end

  @impl true
  def handle_async(:place_details, {:ok, {identity, suggestion, result}}, socket) do
    socket = assign(socket, :details_loading, false)
    form = socket.assigns.form
    location_form = socket.assigns.location_form

    if identity == socket.assigns.form_identity && socket.assigns.can_edit &&
         form[:name].value == suggestion.name &&
         location_form[:address].value == suggestion.address &&
         blank?(form[:link].value) do
      case result do
        {:ok, %{website: website}} when is_binary(website) ->
          socket = change_form(socket, Map.put(form.params || %{}, "link", website))

          {:noreply,
           push_event(socket, "place_details", %{
             id: "accommodation-place-details-#{socket.assigns.id}",
             name: suggestion.name,
             address: suggestion.address,
             website: website,
             description: ""
           })}

        _ ->
          {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_async(:place_details, {:exit, _}, socket),
    do: {:noreply, assign(socket, :details_loading, false)}

  defp blank?(value), do: is_nil(value) || String.trim(value) == ""

  defp change_form(socket, params) do
    location = socket.assigns.selected_location

    location =
      if location && get_in(params, ["location", "address"]) == location["address"],
        do: location

    socket = assign(socket, :selected_location, location)

    changeset =
      case socket.assigns.action do
        :new ->
          Planning.new_accommodation(
            socket.assigns.trip,
            socket.assigns.day_index,
            prepare_params(socket, params)
          )

        :edit ->
          Planning.change_accommodation(
            socket.assigns.accommodation,
            prepare_params(socket, params)
          )
      end

    socket |> assign_form(changeset) |> assign_context()
  end

  defp prepare_params(socket, params) do
    clean = ExpenseForm.preserve_unknown_cost(params, socket.assigns[:accommodation])

    clean =
      case clean do
        %{"expense" => %{"price" => %{"amount" => amount}}} when amount in [nil, ""] ->
          Map.delete(clean, "expense")

        _ ->
          clean
      end

    input = params["location"] || %{}
    location = Map.take(input, ["address"])

    location =
      if socket.assigns.selected_location &&
           socket.assigns.selected_location["address"] == location["address"],
         do: socket.assigns.selected_location,
         else: location

    Map.put(clean, "location", location)
  end

  defp assign_context(socket) do
    form = socket.assigns.form

    {bias, countries, city} =
      Location.context(socket.assigns.trip, form[:start_day].value, form[:end_day].value)

    assign(socket, location_bias: bias, location_country_codes: countries, location_city: city)
  end

  @impl true
  def handle_event("form_changed", %{"accommodation" => params}, socket),
    do: {:noreply, change_form(socket, params)}

  @impl true
  def handle_event("form_submit", %{"accommodation" => accommodation_params}, socket) do
    accommodation_params = prepare_params(socket, accommodation_params)

    if socket.assigns.can_edit do
      FormSubmission.submit_once(socket, fn socket ->
        on_submit(socket, socket.assigns.action, accommodation_params)
      end)
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end

  def handle_event("cancel", _, socket) do
    socket.assigns.on_finish.()

    {:noreply, socket}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    location =
      Ecto.Changeset.get_assoc(changeset, :location) || Location.changeset(%Location{}, %{})

    assign(socket,
      form: to_form(changeset),
      location_form: to_form(location, as: "accommodation[location]")
    )
  end

  defp on_submit(socket, :new, accommodation_params) do
    socket.assigns.trip
    |> Planning.create_accommodation(accommodation_params)
    |> result(socket)
  end

  defp on_submit(socket, :edit, accommodation_params) do
    socket.assigns.accommodation
    |> Planning.update_accommodation(accommodation_params)
    |> result(socket)
  end

  defp result({:ok, _accommodation}, socket) do
    socket.assigns.on_finish.()

    {:noreply, socket}
  end

  defp result({:error, changeset}, socket) do
    {:noreply, socket |> FormSubmission.reset() |> assign_form(changeset)}
  end
end
