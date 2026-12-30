defmodule HamsterTravelWeb.AtlasLive.Plug do
  @moduledoc "Schematic plug faces, with the prongs pointing toward the reader."
  use HamsterTravelWeb, :html

  # Coordinates relative to the centre of each plug face. Flat blades use
  # their angle to the vertical. D and M have different pin diameters.
  @round "M-21 0a21 21 0 1 0 42 0a21 21 0 1 0 -42 0"
  @flat "M-20 0l6 -11h28l6 11 -6 11h-28Z"
  @pair [{-11, 0, 2.6}, {11, 0, 2.6}]
  @faces %{
    "A" => {"M-17 -12h34v24h-34Z", [{-8, 0, :vertical}, {8, 0, :vertical}]},
    "B" => {@round, [{-8, -6, :vertical}, {8, -6, :vertical}, {0, 10, 3}]},
    "C" => {@flat, @pair},
    "D" => {@round, [{-10, 7, 2.6}, {10, 7, 2.6}, {0, -11, 3.6}]},
    "E" => {@round, @pair},
    "F" => {@round, @pair},
    "G" =>
      {"M-21 15v-16L-10 -18h20L21 -1v16Z",
       [{0, -9, :vertical}, {-11, 7, :horizontal}, {11, 7, :horizontal}]},
    "H" => {@round, [{-11, -5, 2.6}, {11, -5, 2.6}, {0, 6, 2.6}]},
    "I" => {@round, [{-8, -6, :right}, {8, -6, :left}, {0, 8, :vertical}]},
    "J" => {@flat, [{-11, -2, 2.5}, {11, -2, 2.5}, {0, 4, 2.5}]},
    "K" => {@round, [{-11, -5, 2.8}, {11, -5, 2.8}, {0, 10, :earth}]},
    "L" =>
      {"M-16 -9h32a9 9 0 0 1 0 18h-32a9 9 0 0 1 0 -18",
       [{-14, 0, 2.6}, {0, 0, 2.6}, {14, 0, 2.6}]},
    "M" => {@round, [{-11, 7, 3.5}, {11, 7, 3.5}, {0, -11, 4.5}]},
    "N" => {@flat, [{-11, -2, 2.6}, {11, -2, 2.6}, {0, 1.5, 2.6}]},
    "O" => {@round, [{-11, -6, 2.8}, {11, -6, 2.8}, {0, 8, 2.8}]}
  }

  attr :type, :string, required: true

  def diagram(assigns) do
    {face, pins} = Map.fetch!(@faces, assigns.type)
    assigns = assign(assigns, face: face, pins: pins)

    ~H"""
    <figure class="atlas-plug">
      <svg
        viewBox="-35 -26 64 58"
        stroke="#382d23"
        stroke-width="1.5"
        stroke-linejoin="round"
        fill="#faf1df"
        aria-hidden="true"
      >
        <path d="M-16 12l-15 15" stroke-width="8" stroke-linecap="round" />
        <path d="M-16 12l-15 15" stroke-width="5" stroke="#c3a77e" stroke-linecap="round" />
        <path :if={@type == "A"} d="M-17 -12l-5 5v24h34l5 -5Z" fill="#b79973" />
        <path :if={@type != "A"} d={@face} transform="translate(-5 5)" fill="#b79973" />
        <path d={@face} />
        <circle :if={@type == "E"} cy="-11" r="3.5" fill="#382d23" />
        <path :if={@type == "F"} d="M-4 -21v7h8v-7Z M-4 21v-7h8v7Z" fill="#c9954d" />
        <g :for={{x, y, pin} <- @pins} transform={"translate(#{x} #{y})"} fill="#dbac62">
          <%= cond do %>
            <% is_number(pin) -> %>
              <path d="M0 0l4 -5" stroke-linecap="round" stroke-width={2 * pin + 1.5} />
              <path
                d="M0 0l4 -5"
                stroke-linecap="round"
                stroke-width={2 * pin - 1.5}
                stroke="#b37c3a"
              />
              <circle cx="4" cy="-5" r={pin} />
            <% pin == :earth -> %>
              <path d="M-4 -2h8v2a4 4 0 0 1 -8 0Z" />
            <% true -> %>
              <g transform={"rotate(#{angle(pin)})"}>
                <path d="M-2 -5h4v11h-4Z" fill="#a96c2d" />
                <path d="M-2 -5l4 -4h4v11l-4 4v-11Z" />
              </g>
          <% end %>
        </g>
      </svg>
      <figcaption>{gettext("Type %{types}", types: @type)}</figcaption>
    </figure>
    """
  end

  defp angle(:vertical), do: 0
  defp angle(:horizontal), do: 90
  defp angle(:left), do: -30
  defp angle(:right), do: 30
end
