defmodule HamsterTravelWeb.Planning.ActivityForm do
  @moduledoc """
  Activity create/edit form.
  """

  use HamsterTravelWeb, :live_component

  alias HamsterTravel.{Places, Planning}
  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravelWeb.{FormSubmission, LocationInput}
  alias HamsterTravelWeb.Planning.{ActivityPlaceDetails, ExpenseForm}

  attr :currency_options, :list, required: true
  attr :action, :atom, required: true
  attr :trip, HamsterTravel.Planning.Trip, required: true
  attr :day_index, :integer, required: true
  attr :on_finish, :fun, required: true
  attr :can_edit, :boolean, default: false
  attr :position, :integer, default: nil

  @location_fields ~w(lat lon location_source location_provider_id location_attribution)

  @impl true
  def render(assigns) do
    ~H"""
    <div id={"activity-place-details-#{@id}"} phx-hook="ActivityPlaceDetails">
      <.form
        id={"activity-form-#{@id}"}
        for={@form}
        as={:activity}
        phx-target={@myself}
        phx-submit="form_submit"
        phx-change="form_changed"
        phx-mounted={JS.focus_first(to: "#activity-form-#{@id}")}
        class="space-y-4"
      >
        <div
          :if={@position}
          class="flex items-center gap-3 rounded-md border border-primary-200 bg-primary-50 px-3 py-2 text-primary-950 dark:border-primary-900 dark:bg-primary-950/30 dark:text-primary-100"
        >
          <span class="inline-flex h-8 min-w-8 shrink-0 items-center justify-center rounded-md bg-primary-100 px-2 text-sm font-semibold tabular-nums dark:bg-primary-900">
            {@position}
          </span>
          <div class="min-w-0">
            <p class="text-sm font-semibold leading-snug">
              {activity_form_title(assigns)}
            </p>
          </div>
        </div>

        <div class="grid grid-cols-1 gap-4 md:grid-cols-3 md:gap-8 items-stretch">
          <div class="space-y-4 md:col-span-1">
            <div class="flex flex-col gap-4 sm:flex-row sm:items-start">
              <div class="grow">
                <.live_component
                  module={LocationInput}
                  id={"activity-name-location-#{@id}"}
                  field={@form[:name]}
                  mode={:place}
                  bias={@location_bias}
                  country_codes={@location_country_codes}
                  city={@location_city}
                  search_enabled={@can_edit}
                  on_select={fn selection -> send_update(@myself, location_selected: selection) end}
                  label={gettext("Activity Name")}
                  placeholder={gettext("e.g. Visit the Louvre")}
                  required
                />
              </div>
              <div class="flex flex-col gap-1">
                <.label>{gettext("Priority")}</.label>
                <.rating_input field={@form[:priority]} max={3} icon="hero-star-solid" />
              </div>
            </div>

            <.inputs_for :let={expense_form} field={@form[:expense]}>
              <.money_input
                id={"activity-expense-price-#{@id}"}
                field={expense_form[:price]}
                label={gettext("Price")}
                default_currency={@trip.currency}
                currency_options={@currency_options}
                blank_zero={@action == :new}
              />
            </.inputs_for>

            <.field
              field={@form[:link]}
              type="text"
              label={gettext("Link")}
              placeholder="https://..."
            />

            <.live_component
              module={LocationInput}
              id={"activity-address-location-#{@id}"}
              field={@form[:address]}
              mode={:address}
              bias={@location_bias}
              country_codes={@location_country_codes}
              city={@location_city}
              search_enabled={@can_edit}
              required={false}
              on_select={fn selection -> send_update(@myself, location_selected: selection) end}
              label={gettext("Address")}
              placeholder={gettext("e.g. Rue de Rivoli, 75001 Paris")}
            />

            <div class="hidden md:flex justify-between mt-2">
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
          </div>

          <div class="md:col-span-2 flex flex-col h-full">
            <p
              :if={@details_loading}
              role="status"
              class="mb-2 text-sm text-gray-500 dark:text-gray-400"
            >
              {gettext("Loading place details…")}
            </p>
            <.formatted_text_area
              field={@form[:description]}
              label={gettext("Description")}
              wrapper_class="mb-0 flex-1 flex flex-col h-full"
              class="mt-0 flex-1 min-h-0"
              content_class="py-0 min-h-0"
            />
          </div>
        </div>

        <div class="flex md:hidden justify-between mt-4">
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

        <.field field={@form[:day_index]} type="hidden" />
      </.form>
    </div>
    """
  end

  @impl true
  def update(%{location_selected: selection}, socket) do
    if socket.assigns.can_edit do
      %{suggestion: suggestion, mode: mode, params: params} = selection
      params = Map.drop(params, @location_fields) |> Map.put("address", suggestion.address)
      params = if mode == :place, do: Map.put(params, "name", suggestion.name), else: params

      location =
        Map.put(PlaceSuggestion.location_attrs(suggestion, mode), "address", suggestion.address)

      socket = socket |> cancel_async(:place_details) |> assign(:details_loading, false)
      socket = assign(socket, :selected_location, location)
      socket = change_form(socket, params)
      {:ok, maybe_load_details(socket, suggestion, mode)}
    else
      {:ok, socket}
    end
  end

  def update(assigns, socket) do
    identity = {assigns.action, assigns[:activity] && assigns.activity.id, assigns.id}
    {bias, countries, city} = location_context(assigns.trip, assigns.day_index)
    initialize? = socket.assigns[:form_identity] != identity

    socket =
      socket
      |> assign(assigns)
      |> assign(:form_identity, identity)
      |> assign(:location_bias, bias)
      |> assign(:location_country_codes, countries)
      |> assign(:location_city, city)
      |> assign_new(:selected_location, fn -> nil end)
      |> assign_new(:details_loading, fn -> false end)
      |> FormSubmission.init()

    socket =
      if initialize? do
        socket
        |> cancel_async(:place_details)
        |> assign(selected_location: nil, details_loading: false)
        |> change_form(%{})
        |> maybe_load_existing_details()
      else
        socket
      end

    {:ok, socket}
  end

  defp maybe_load_details(socket, suggestion, mode, options \\ [])

  defp maybe_load_details(socket, %{provider_id: id} = suggestion, :place, options)
       when is_binary(id) do
    form = socket.assigns.form
    language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)
    fill_description? = ActivityPlaceDetails.empty_description?(form[:description].value)
    fill_link? = blank?(form[:link].value)

    fill_name? =
      Keyword.get(options, :rename?, true) &&
        PlaceSuggestion.needs_name_fallback?(suggestion.name, language)

    if fill_description? || fill_link? || fill_name? do
      identity = socket.assigns.form_identity

      socket
      |> assign(:details_loading, true)
      |> start_async(:place_details, fn ->
        {identity, suggestion, fill_description?, fill_link?, fill_name?,
         Places.place_details(suggestion, language: language, introduction: fill_description?)}
      end)
    else
      socket
    end
  end

  defp maybe_load_details(socket, _, _, _), do: socket

  defp maybe_load_existing_details(
         %{assigns: %{action: :edit, can_edit: true, activity: activity}} = socket
       ) do
    if activity.location_source == :geoapify_place && is_binary(activity.location_provider_id) do
      suggestion = %PlaceSuggestion{
        name: activity.name,
        address: activity.address,
        provider_id: activity.location_provider_id
      }

      maybe_load_details(socket, suggestion, :place, rename?: false)
    else
      socket
    end
  end

  defp maybe_load_existing_details(socket), do: socket

  @impl true
  def handle_async(
        :place_details,
        {:ok, {identity, suggestion, fill_description?, fill_link?, fill_name?, result}},
        socket
      ) do
    socket = assign(socket, :details_loading, false)

    if current_details_selection?(socket, identity, suggestion) do
      case result do
        {:ok, details} ->
          {:noreply,
           apply_details(socket, suggestion, details, fill_description?, fill_link?, fill_name?)}

        _ ->
          {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_async(:place_details, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, :details_loading, false)}

  defp current_details_selection?(socket, identity, suggestion) do
    form = socket.assigns.form

    identity == socket.assigns.form_identity && form[:name].value == suggestion.name &&
      form[:address].value == suggestion.address && socket.assigns.can_edit
  end

  defp apply_details(socket, suggestion, details, fill_description?, fill_link?, fill_name?) do
    form = socket.assigns.form

    description =
      if fill_description? && ActivityPlaceDetails.empty_description?(form[:description].value),
        do: ActivityPlaceDetails.description(details),
        else: ""

    website = if fill_link? && blank?(form[:link].value), do: details.website
    name = if fill_name?, do: details.name

    params =
      (form.params || %{})
      |> put_detail("link", website)
      |> put_detail("description", description)
      |> put_detail("name", name)

    socket
    |> change_form(params)
    |> push_event("activity_place_details", %{
      id: "activity-place-details-#{socket.assigns.id}",
      name: suggestion.name,
      replacement_name: name,
      address: suggestion.address,
      website: website,
      description: description
    })
  end

  defp put_detail(params, _key, value) when value in [nil, ""], do: params
  defp put_detail(params, key, value), do: Map.put(params, key, value)

  defp blank?(value), do: is_nil(value) || String.trim(value) == ""

  @impl true
  def handle_event("form_changed", %{"activity" => activity_params}, socket) do
    {:noreply, change_form(socket, activity_params)}
  end

  @impl true
  def handle_event("form_submit", %{"activity" => activity_params}, socket) do
    activity_params = prepare_params(socket, activity_params)

    if socket.assigns.can_edit do
      activity_params = default_blank_cost(activity_params)

      FormSubmission.submit_once(socket, fn socket ->
        on_submit(socket, socket.assigns.action, activity_params)
      end)
    else
      {:noreply, put_flash(socket, :error, gettext("Only trip participants can edit this trip."))}
    end
  end

  def handle_event("cancel", _, socket) do
    socket.assigns.on_finish.()

    {:noreply, socket}
  end

  defp change_form(socket, params) do
    location = socket.assigns.selected_location
    location = if location && params["address"] == location["address"], do: location
    socket = assign(socket, :selected_location, location)
    params = prepare_params(socket, params) |> default_blank_cost()

    changeset =
      case socket.assigns.action do
        :new -> Planning.new_activity(socket.assigns.trip, socket.assigns.day_index, params)
        :edit -> Planning.change_activity(socket.assigns.activity, params)
      end

    assign_form(socket, changeset)
  end

  defp prepare_params(socket, params) do
    params =
      params
      |> Map.drop(@location_fields)
      |> ExpenseForm.preserve_unknown_cost(socket.assigns[:activity])

    case socket.assigns.selected_location do
      %{"address" => address} = location ->
        if address == params["address"],
          do: Map.merge(params, Map.delete(location, "address")),
          else: params

      _ ->
        params
    end
  end

  defp location_context(%{destinations: destinations}, day) when is_list(destinations) do
    current = Enum.filter(destinations, &(&1.start_day <= day && &1.end_day >= day))
    scope = if current == [], do: destinations, else: current

    cities =
      scope
      |> Enum.flat_map(fn
        %{city: %{lat: lat, lon: lon, country_code: country, name: name}} ->
          [{lat, lon, country, name}]

        _ ->
          []
      end)
      |> Enum.uniq()

    countries = cities |> Enum.map(&elem(&1, 2)) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    {bias, city} =
      case cities do
        [{lat, lon, _, name}] -> {{lat, lon}, name}
        _ -> {nil, nil}
      end

    {bias, countries, city}
  end

  defp location_context(_, _), do: {nil, [], nil}

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  defp default_blank_cost(%{"expense" => %{"price" => %{"amount" => amount}}} = params)
       when amount in [nil, ""] do
    put_in(params, ["expense", "price", "amount"], "0")
  end

  defp default_blank_cost(params), do: params

  defp on_submit(socket, :new, activity_params) do
    socket.assigns.trip
    |> Planning.create_activity(activity_params)
    |> result(socket)
  end

  defp on_submit(socket, :edit, activity_params) do
    socket.assigns.activity
    |> Planning.update_activity(activity_params)
    |> result(socket)
  end

  defp result({:ok, _activity}, socket) do
    socket.assigns.on_finish.()

    {:noreply, socket}
  end

  defp result({:error, changeset}, socket) do
    {:noreply, socket |> FormSubmission.reset() |> assign_form(changeset)}
  end

  defp activity_form_title(%{action: :new}) do
    gettext("Add new activity")
  end

  defp activity_form_title(%{action: :edit, activity: activity}) do
    activity.name
  end
end
