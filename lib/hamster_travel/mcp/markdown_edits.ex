defmodule HamsterTravel.Mcp.MarkdownEdits do
  @moduledoc false

  alias HamsterTravel.Mcp.{Markdown, MarkdownSource}
  alias HamsterTravel.Utilities.HtmlScrubber

  @spec apply(String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | {:error, String.t(), String.t()}
  def apply(html, "", replacement), do: {:ok, html <> Markdown.to_html(replacement)}

  def apply(html, find, replacement) do
    markdown = Markdown.to_markdown(html)

    with {:ok, offset} <- match_once(markdown, find),
         target = String.replace(markdown, find, replacement, global: false),
         :ok <- safe_links(target) do
      case literal_edit(html, find, replacement, target) do
        {:ok, edited} -> {:ok, edited}
        :fallback -> edit_blocks(html, find, replacement, offset, target)
      end
    end
  end

  defp match_once(text, find) do
    case :binary.match(text, find) do
      :nomatch ->
        conflict()

      {offset, _} ->
        scope = {offset + 1, byte_size(text) - offset - 1}

        if :binary.match(text, find, scope: scope) == :nomatch,
          do: {:ok, offset},
          else: conflict()
    end
  end

  defp literal_edit(html, find, replacement, target) do
    with {:ok, _} <- match_once(html, find),
         rendered = Markdown.inline_html(replacement),
         edited = String.replace(html, find, rendered, global: false),
         baseline = HtmlSanitizeEx.Scrubber.scrub(html, HtmlScrubber),
         expected = String.replace(baseline, find, rendered, global: false),
         true <- HtmlSanitizeEx.Scrubber.scrub(edited, HtmlScrubber) == expected,
         true <- Markdown.to_markdown(edited) == canonical(target) do
      {:ok, edited}
    else
      _ -> :fallback
    end
  end

  defp edit_blocks(html, find, replacement, offset, target) do
    blocks = mapped_blocks(html)
    nonempty = Enum.reject(blocks, &(&1.markdown == ""))
    first = nonempty |> Enum.filter(&(&1.first <= offset)) |> List.last()
    last = Enum.find(nonempty, &(&1.last >= offset + byte_size(find)))
    selected = Enum.filter(nonempty, &(&1.index >= first.index and &1.index <= last.index))
    replace_blocks(blocks, selected, find, replacement, offset, target)
  end

  defp replace_blocks(_blocks, [], _find, _replacement, _offset, _target), do: conflict()

  defp replace_blocks(blocks, selected, find, replacement, offset, target) do
    first = hd(selected)
    last = List.last(selected)
    middle = Enum.map_join(selected, "\n\n", & &1.markdown)
    local_offset = offset - first.first

    edited_markdown =
      binary_part(middle, 0, local_offset) <>
        replacement <>
        binary_part(
          middle,
          local_offset + byte_size(find),
          byte_size(middle) - local_offset - byte_size(find)
        )

    prefix = Enum.take(blocks, first.index)
    suffix = Enum.drop(blocks, last.index + 1)

    edited =
      Enum.map_join(prefix, & &1.html) <>
        Markdown.to_html(edited_markdown) <> Enum.map_join(suffix, & &1.html)

    if Markdown.to_markdown(edited) == canonical(target), do: {:ok, edited}, else: conflict()
  end

  defp mapped_blocks(html) do
    blocks =
      html
      |> MarkdownSource.blocks()
      |> Enum.map(&%{html: &1, markdown: Markdown.to_markdown(&1)})

    joined = blocks |> Enum.reject(&(&1.markdown == "")) |> Enum.map_join("\n\n", & &1.markdown)

    blocks =
      if joined == Markdown.to_markdown(html),
        do: blocks,
        else: [%{html: html, markdown: Markdown.to_markdown(html)}]

    {blocks, _} =
      blocks
      |> Enum.with_index()
      |> Enum.map_reduce(0, fn {block, index}, offset ->
        last = offset + byte_size(block.markdown)

        {Map.merge(block, %{first: offset, last: last, index: index}),
         if(block.markdown == "", do: offset, else: last + 2)}
      end)

    blocks
  end

  defp safe_links(markdown) do
    html = MDEx.to_html!(markdown, render: [unsafe: true])

    unsafe? =
      html
      |> Floki.parse_fragment!()
      |> Floki.find("a[href]")
      |> Enum.any?(fn {_, attrs, _} ->
        {_, href} = List.keyfind(attrs, "href", 0)
        URI.parse(href).scheme not in [nil, "http", "https", "mailto"]
      end)

    if unsafe?,
      do: {:error, "invalid_arguments", "Links must use safe HTTP, HTTPS or mailto destinations"},
      else: :ok
  end

  defp canonical(markdown), do: markdown |> Markdown.to_html() |> Markdown.to_markdown()

  defp conflict,
    do:
      {:error, "text_edit_conflict",
       "Markdown excerpt must match exactly once; reread full prose and reconcile"}
end
