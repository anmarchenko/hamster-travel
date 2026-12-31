defmodule HamsterTravelWeb.AtlasLive.Soul do
  @moduledoc "Opening essays and illustrated cultural and natural symbols in the country reader."
  use HamsterTravelWeb, :html

  path = Path.expand("../../../../priv/atlas/soul.json", __DIR__)
  @external_resource path
  @stories path |> File.read!() |> Jason.decode!()

  @doc "A sourced country illustration for a journal margin."
  def journal_detail(iso, index) do
    with %{"symbols" => symbols} <- @stories[iso],
         %{} = item <- Enum.at(symbols, index) do
      copy = item[Gettext.get_locale(HamsterTravel.Utilities.Gettext)] || item["en"]

      %{
        art: art_path(item["art"]),
        title: copy["title"],
        note: copy["note"],
        source: item["source"],
        publisher: item["publisher"]
      }
    end
  end

  @spec pages(String.t()) :: [String.t()]
  def pages(iso) do
    case @stories[iso] do
      nil -> []
      story -> ["soul" | Enum.map(spreads(story), &elem(&1, 0))]
    end
  end

  defp spreads(story) do
    story["symbols"]
    |> Enum.chunk_every(2)
    |> Enum.with_index(fn pair, i -> {"symbols-#{i + 1}", pair} end)
  end

  attr :book, :map, required: true
  attr :page, :string, required: true

  def spread(assigns) do
    iso = assigns.book.country.iso
    story = Map.fetch!(@stories, iso)
    locale = Gettext.get_locale(HamsterTravel.Utilities.Gettext)

    assigns =
      assign(assigns,
        locale: locale,
        intro: story[locale] || story["en"],
        symbols: List.keyfind(spreads(story), assigns.page, 0)
      )

    ~H"""
    <%= if @page == "soul" do %>
      <article class="soul-essay">
        <div>
          <span class="landmark-location">{@book.title}</span>
          <h1>{@intro["title"]}</h1>
          <p :for={paragraph <- @intro["story"]}>{paragraph}</p>
        </div>
        <div>
          <p :for={paragraph <- @intro["visit"]}>{paragraph}</p>
        </div>
      </article>
    <% else %>
      <% {_, symbols} = @symbols %>
      <h1 class="sr-only">{@book.title} · {gettext("Soul")}</h1>
      <section
        :for={symbol <- symbols}
        class={["atlas-landmark", length(symbols) == 1 && "landmark-solo"]}
      >
        <% copy = symbol[@locale] || symbol["en"] %>
        <a
          class="landmark-art"
          href={symbol["source"]}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={copy["title"] <> " · " <> symbol["publisher"]}
        >
          <img src={art_path(symbol["art"])} width="360" height="252" alt="" />
        </a>
        <div class="landmark-copy">
          <p class="landmark-location">{copy["category"]}</p>
          <h2>{copy["title"]}</h2>
          <p class="landmark-note">{copy["note"]}</p>
          <footer>
            <a href={symbol["source"]} target="_blank" rel="noopener noreferrer">
              {symbol["publisher"]} <.icon name="hero-arrow-up-right" class="size-4" />
            </a>
          </footer>
        </div>
      </section>
    <% end %>
    """
  end

  defp art_path(name), do: ~p"/images/atlas/soul/#{name <> ".svg"}"
end
