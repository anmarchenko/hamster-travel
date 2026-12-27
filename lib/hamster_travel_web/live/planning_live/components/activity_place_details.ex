defmodule HamsterTravelWeb.Planning.ActivityPlaceDetails do
  @moduledoc false

  use Gettext, backend: HamsterTravel.Utilities.Gettext

  alias HamsterTravel.Places.PlaceDetails

  @spec empty_description?(String.t() | nil) :: boolean()
  def empty_description?(nil), do: true

  def empty_description?(html) do
    fragment = Floki.parse_fragment!(html)

    Floki.find(fragment, "img, iframe, video, audio, hr, input, table") == [] &&
      fragment |> Floki.text() |> String.replace("\u00A0", " ") |> String.trim() == ""
  end

  @spec description(PlaceDetails.t()) :: String.t()
  def description(details) do
    intro =
      if details.introduction && details.wikipedia_url do
        "<p>#{escape(details.introduction)}</p><p>" <>
          "<a href=\"#{escape(details.wikipedia_url)}\">#{gettext("Wikipedia")}</a> " <>
          "(<a href=\"https://creativecommons.org/licenses/by-sa/4.0/\">CC BY-SA 4.0</a>)</p>"
      end

    hours =
      if is_binary(details.opening_hours) && String.trim(details.opening_hours) != "" do
        schedule =
          details.opening_hours |> opening_hours() |> escape() |> String.replace("\n", "<br>")

        "<p><strong>#{gettext("Opening hours")}</strong><br>#{schedule}</p>"
      end

    Enum.join([intro, hours] |> Enum.reject(&is_nil/1))
  end

  @spec opening_hours(String.t()) :: String.t()
  def opening_hours("24/7"), do: gettext("Open 24 hours")

  def opening_hours(value) do
    # Keep quoted provider comments intact while translating schedule tokens.
    ~r/("[^"]*")/
    |> Regex.split(value, include_captures: true)
    |> Enum.map_join(fn part ->
      if String.starts_with?(part, "\""), do: part, else: translate_tokens(part)
    end)
  end

  @spec bookmark_description(PlaceDetails.t()) :: String.t()
  def bookmark_description(%{opening_hours: hours}) when is_binary(hours) and hours != "",
    do: gettext("Opening hours") <> "\n" <> opening_hours(hours)

  def bookmark_description(_), do: ""

  defp translate_tokens(value) do
    tokens = %{
      "Mo" => gettext("Mon"),
      "Tu" => gettext("Tue"),
      "We" => gettext("Wed"),
      "Th" => gettext("Thu"),
      "Fr" => gettext("Fri"),
      "Sa" => gettext("Sat"),
      "Su" => gettext("Sun"),
      "PH" => gettext("public holidays"),
      "SH" => gettext("school holidays"),
      "off" => gettext("closed"),
      "closed" => gettext("closed"),
      "open" => gettext("open"),
      "sunrise" => gettext("sunrise"),
      "sunset" => gettext("sunset"),
      "dawn" => gettext("dawn"),
      "dusk" => gettext("dusk"),
      "Jan" => gettext("Jan"),
      "Feb" => gettext("Feb"),
      "Mar" => gettext("Mar"),
      "Apr" => gettext("Apr"),
      "May" => gettext("May"),
      "Jun" => gettext("Jun"),
      "Jul" => gettext("Jul"),
      "Aug" => gettext("Aug"),
      "Sep" => gettext("Sep"),
      "Oct" => gettext("Oct"),
      "Nov" => gettext("Nov"),
      "Dec" => gettext("Dec"),
      "week" => gettext("week"),
      "easter" => gettext("Easter")
    }

    ~r/\b[A-Za-z]+\b/
    |> Regex.replace(value, fn token -> Map.get(tokens, token, token) end)
    |> String.replace(~r/;\s*/, "\n")
    |> String.replace(~r/,\s*/, ", ")
  end

  defp escape(value), do: value |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
