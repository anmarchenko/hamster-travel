defmodule HamsterTravel.Mcp.JournalSchema do
  @moduledoc false
  alias HamsterTravel.Mcp.Schema, as: S

  def changes do
    S.object(%{
      "title" => S.nullable(text(160)),
      "cover" => S.nullable(key()),
      "photo_art" => S.nullable(key()),
      "opening" => S.nullable(opening()),
      "days" => S.array(day(), 30),
      "discoveries" => S.array(discovery(), 60),
      "remove_days" => S.array(index(), 30),
      "remove_discoveries" => S.array(key(), 60),
      "remove_illustrations" => S.array(key(), 120),
      "memories" =>
        S.array(
          S.object(%{"day_index" => index(), "body" => S.string(2000)}, ~w(day_index body)),
          30
        )
    })
  end

  def attachment do
    S.object(
      %{
        "download_url" => S.string(8000),
        "file_id" => S.string(200),
        "file_name" => S.string(255),
        "mime_type" => S.string(100)
      },
      ~w(download_url file_id)
    )
  end

  defp index, do: S.integer(0, 29)
  defp key, do: S.string(60)
  defp text(limit), do: S.object(%{"en" => S.string(limit), "ru" => S.string(limit)}, ["en"])

  defp shared do
    %{
      "title" => text(180),
      "left" => key(),
      "right" => key(),
      "left_width" => S.integer(20, 100),
      "right_width" => S.integer(20, 100),
      "caption" => text(180),
      "source" => S.string(1500),
      "credit" => S.string(90),
      "note" => text(1200),
      "body" => text(1200)
    }
  end

  defp opening do
    S.object(
      Map.merge(shared(), %{
        "stops" =>
          S.array(
            S.object(%{"day_index" => index(), "text" => text(120)}, ~w(day_index text)),
            30
          ),
        "labels" =>
          S.array(
            S.object(
              %{
                "x" => S.integer(0, 560),
                "y" => S.integer(0, 600),
                "text" => text(90),
                "day_index" => index(),
                "size" => S.integer(10, 48),
                "rotate" => S.integer(-180, 180),
                "anchor" => S.enum(~w(start end middle))
              },
              ~w(x y)
            ),
            50
          )
      }),
      ["title"]
    )
  end

  defp day do
    S.object(
      Map.merge(shared(), %{
        "day_index" => index(),
        "place" => text(120),
        "link" => key(),
        "show_plan" => %{"type" => "boolean"},
        "show_excerpt" => %{"type" => "boolean"}
      }),
      ["day_index"]
    )
  end

  defp discovery do
    S.object(
      Map.merge(shared(), %{
        "key" => key(),
        "day_index" => index(),
        "place" => text(120),
        "position" => S.integer(0, 99),
        "subtitle" => text(120),
        "left_caption" => text(240),
        "sources" =>
          S.array(S.object(%{"url" => S.string(1500), "label" => S.string(90)}, ~w(url label)), 6)
      }),
      ~w(key day_index title)
    )
  end
end
