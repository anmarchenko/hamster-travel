defmodule HamsterTravelWeb.Planning.BookmarkedPlaceForm do
  @moduledoc "Creates and edits trip-wide bookmarked places."
  use HamsterTravelWeb, :live_component

  alias HamsterTravel.{Places, Planning}
  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravel.Planning.Location
  alias HamsterTravelWeb.{FormSubmission, LocationInput}
  alias HamsterTravelWeb.Planning.ActivityPlaceDetails

  @impl true
  def update(%{location_selected: %{suggestion: suggestion, mode: mode, params: params}}, socket) do
    if socket.assigns.can_edit do
      location =
        Map.put(PlaceSuggestion.location_attrs(suggestion, mode), "address", suggestion.address)

      params = if mode == :place, do: Map.put(params, "name", suggestion.name), else: params

      socket =
        socket
        |> cancel_async(:bookmark_details)
        |> assign(selected_location: location, details_loading: false)

      socket = change_form(socket, Map.put(params, "location", location))

      if mode == :place && blank?(socket.assigns.form[:description].value) do
        language = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

        {:ok,
         socket
         |> assign(:details_loading, true)
         |> start_async(:bookmark_details, fn ->
           {location, Places.place_details(suggestion, language: language, introduction: false)}
         end)}
      else
        {:ok, socket}
      end
    else
      {:ok, socket}
    end
  end

  def update(assigns, socket) do
    identity = {assigns.action, assigns.place.id}
    initialize? = socket.assigns[:identity] != identity
    {bias, countries, city} = Location.context(assigns.trip, assigns.day)

    socket =
      socket
      |> assign(assigns)
      |> assign(identity: identity, bias: bias, countries: countries, city: city)
      |> assign_new(:selected_location, fn -> nil end)
      |> assign_new(:details_loading, fn -> false end)
      |> assign_new(:error, fn -> nil end)
      |> FormSubmission.init()

    {:ok, if(initialize?, do: change_form(socket, %{}), else: socket)}
  end

  attr :place, HamsterTravel.Planning.BookmarkedPlace, required: true
  attr :trip, HamsterTravel.Planning.Trip, required: true
  attr :current_user, :any, required: true
  attr :can_edit, :boolean, required: true
  attr :day, :integer, required: true
  attr :on_finish, :fun, required: true
  attr :action, :atom, values: [:new, :edit], required: true

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <h2 class="mb-5 text-lg font-semibold">
        {if @action == :new, do: gettext("Bookmark place"), else: gettext("Edit bookmarked place")}
      </h2>
      <.form
        for={@form}
        id="bookmarked-place-form"
        phx-change="form_changed"
        phx-submit="form_submit"
        phx-target={@myself}
        phx-mounted={JS.focus_first(to: "#bookmarked-place-form")}
        class="space-y-5"
      >
        <p :if={@error} role="alert" class="text-sm text-red-600">{@error}</p>
        <.live_component
          module={LocationInput}
          id="bookmark-name-input"
          field={@form[:name]}
          form_name="bookmarked_place"
          mode={:place}
          label={gettext("Name")}
          required
          bias={@bias}
          country_codes={@countries}
          city={@city}
          search_enabled={@can_edit}
          on_select={fn selection -> send_update(@myself, location_selected: selection) end}
        />
        <.live_component
          module={LocationInput}
          id="bookmark-address-input"
          field={@location_form[:address]}
          form_name="bookmarked_place"
          mode={:address}
          label={gettext("Address")}
          bias={@bias}
          country_codes={@countries}
          city={@city}
          search_enabled={@can_edit}
          on_select={fn selection -> send_update(@myself, location_selected: selection) end}
        />
        <.field
          field={@form[:description]}
          type="textarea"
          label={gettext("Description")}
          rows="8"
          placeholder={gettext("Opening hours and a short comment")}
        />
        <p :if={@details_loading} role="status" class="text-sm text-zinc-500">
          {gettext("Loading place details…")}
        </p>
        <div class="flex justify-between gap-3">
          <.button type="button" color="light" phx-click="cancel" phx-target={@myself}>{gettext(
            "Cancel"
          )}</.button>
          <.button
            type="submit"
            disabled={!@can_edit || @details_loading || @submitting}
            phx-disable-with={gettext("Save")}
          >{gettext("Save")}</.button>
        </div>
      </.form>
    </div>
    """
  end

  @impl true
  def handle_event("form_changed", %{"bookmarked_place" => params}, socket),
    do: {:noreply, change_form(socket, params)}

  def handle_event("form_submit", %{"bookmarked_place" => params}, socket) do
    FormSubmission.submit_once(socket, fn socket ->
      params = prepare_params(socket, params)

      case save(socket, params) do
        {:ok, _} ->
          socket.assigns.on_finish.()
          {:noreply, socket}

        {:error, %Ecto.Changeset{} = changeset} ->
          {:noreply, socket |> FormSubmission.reset() |> assign_form(changeset)}

        _ ->
          {:noreply,
           socket
           |> FormSubmission.reset()
           |> assign(:error, gettext("Could not save this bookmarked place."))}
      end
    end)
  end

  def handle_event("cancel", _, socket) do
    socket.assigns.on_finish.()
    {:noreply, socket}
  end

  @impl true
  def handle_async(:bookmark_details, {:ok, {location, {:ok, details}}}, socket) do
    params = socket.assigns.form.params || %{}

    params =
      if socket.assigns.selected_location == location && blank?(params["description"]),
        do: Map.put(params, "description", ActivityPlaceDetails.bookmark_description(details)),
        else: params

    {:noreply, socket |> assign(:details_loading, false) |> change_form(params)}
  end

  def handle_async(:bookmark_details, _, socket),
    do: {:noreply, assign(socket, :details_loading, false)}

  defp change_form(socket, params) do
    selected = socket.assigns.selected_location

    selected =
      if selected && get_in(params, ["location", "address"]) == selected["address"], do: selected

    socket = assign(socket, :selected_location, selected)

    changeset =
      Planning.change_bookmarked_place(socket.assigns.place, prepare_params(socket, params))

    changeset = if params == %{}, do: changeset, else: %{changeset | action: :validate}
    assign_form(socket, changeset)
  end

  defp prepare_params(socket, params) do
    location = Map.take(params["location"] || %{}, ["address"])
    address = location["address"]

    location =
      case socket.assigns.selected_location do
        %{"address" => ^address} = selected -> selected
        _ -> location
      end

    params |> Map.take(["name", "description"]) |> Map.put("location", location)
  end

  defp assign_form(socket, changeset) do
    location =
      Ecto.Changeset.get_assoc(changeset, :location) || Location.changeset(%Location{}, %{})

    assign(socket,
      form: to_form(changeset),
      location_form: to_form(location, as: "bookmarked_place[location]")
    )
  end

  defp blank?(value), do: value in [nil, ""]

  defp save(%{assigns: %{action: :new} = assigns}, params),
    do: Planning.create_bookmarked_place(assigns.trip, assigns.current_user, params)

  defp save(%{assigns: assigns}, params),
    do:
      Planning.update_bookmarked_place(
        assigns.trip,
        assigns.current_user,
        assigns.place.id,
        params
      )
end
