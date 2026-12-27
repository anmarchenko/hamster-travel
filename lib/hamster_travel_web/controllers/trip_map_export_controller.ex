defmodule HamsterTravelWeb.TripMapExportController do
  use HamsterTravelWeb, :controller

  alias HamsterTravel.Planning

  def show(conn, %{"trip_slug" => slug, "format" => format}) do
    user = conn.assigns.current_user
    Gettext.put_locale(HamsterTravel.Utilities.Gettext, user.locale || "en")
    trip = Planning.fetch_trip!(slug, user)

    case Planning.export_map(trip, format) do
      {:ok, file} ->
        conn
        |> put_resp_header("cache-control", "private, no-store")
        |> send_download({:binary, file.data},
          filename: file.filename,
          content_type: file.content_type
        )

      {:error, :unknown_format} ->
        send_resp(conn, :not_found, "")

      {:error, :no_coordinates} ->
        conn
        |> put_flash(:error, gettext("Add coordinates to a place to export the map."))
        |> redirect(to: ~p"/trips/#{trip.slug}")
    end
  end
end
