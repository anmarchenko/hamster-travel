defmodule HamsterTravelWeb.Mcp.OAuthHTML do
  use HamsterTravelWeb, :html

  def consent(assigns) do
    ~H"""
    <div class="mx-auto max-w-lg p-8">
      <h1 class="text-xl font-bold">{gettext("Connect Hamster Travel")}</h1>
      <p class="my-4">
        {gettext("Allow %{client} to access your travel plans?", client: @client.name)}
      </p>
      <p :if={String.contains?(@scope, "travel:read")}>
        {gettext("Read trips that you can access, including private trip details and notes.")}
      </p>
      <p :if={String.contains?(@scope, "travel:write")}>
        {gettext("Create trips and edit or delete itinerary items in trips you can edit.")}
      </p>
      <.form for={%{}} action={~p"/oauth/authorize"} class="mt-6 flex gap-4">
        <input type="hidden" name="consent" value={@consent} />
        <button
          type="submit"
          name="decision"
          value="allow"
          class="rounded bg-primary-600 px-4 py-2 text-white"
        >
          {gettext("Allow")}
        </button>
        <button type="submit" name="decision" value="deny" class="rounded border px-4 py-2">
          {gettext("Cancel")}
        </button>
      </.form>
    </div>
    """
  end
end
