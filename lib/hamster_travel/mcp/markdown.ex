defmodule HamsterTravel.Mcp.Markdown do
  @moduledoc "Markdown at the MCP boundary; existing planning records retain editor-compatible HTML."

  alias HamsterTravel.Utilities.HtmlScrubber

  @options [extension: [tasklist: true, strikethrough: true], render: [unsafe: true]]

  @spec to_markdown(String.t() | nil) :: String.t()
  def to_markdown(nil), do: ""

  def to_markdown(html) do
    html |> Floki.parse_fragment!() |> render() |> String.trim()
  end

  @spec to_html(String.t()) :: String.t()
  def to_html(markdown) do
    markdown
    |> MDEx.to_html!(@options)
    |> Floki.parse_fragment!()
    |> Enum.map(&editor_node/1)
    |> Floki.raw_html()
    |> HtmlSanitizeEx.Scrubber.scrub(HtmlScrubber)
  end

  @spec inline_html(String.t()) :: String.t()
  def inline_html(markdown) do
    case markdown |> to_html() |> Floki.parse_fragment!() do
      [{"p", _, children}] -> Floki.raw_html(children)
      nodes -> Floki.raw_html(nodes)
    end
  end

  defp render(nodes) when is_list(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.reduce("", fn {node, index}, result ->
      chunk = render_context(node, Enum.at(nodes, index - 1), Enum.at(nodes, index + 1))

      cond do
        match?({"br", _, _}, node) ->
          append_break(result, chunk)

        index > 0 and adjacent_lists?(Enum.at(nodes, index - 1), node) ->
          String.trim_trailing(result, "\n") <> "\n" <> String.trim_leading(chunk, "\n")

        String.ends_with?(result, "  \n") ->
          result <> String.trim_leading(chunk, " ")

        String.ends_with?(result, "\n\n") and String.trim(chunk) == "" ->
          result

        String.ends_with?(result, "\n\n") ->
          result <> String.trim_leading(chunk, "\n")

        true ->
          result <> chunk
      end
    end)
  end

  defp render(text) when is_binary(text), do: text |> String.replace(~r/\s+/u, " ") |> escape()
  defp render({:comment, _}), do: ""
  defp render({tag, _, _}) when tag in ~w(script style), do: ""
  defp render({"br", _, _}), do: "  \n"
  defp render({"hr", _, _}), do: "\n\n---\n\n"
  defp render({tag, _, children}) when tag in ~w(p div), do: block(render(children))
  defp render({tag, _, children}) when tag in ~w(strong b), do: wrap(render(children), "**")
  defp render({tag, _, children}) when tag in ~w(em i), do: wrap(render(children), "*")
  defp render({tag, _, children}) when tag in ~w(s strike del), do: wrap(render(children), "~~")
  defp render({"u", _, children}), do: "<u>" <> render(children) <> "</u>"

  defp render({"a", attrs, children}) do
    label = render(children)

    case attr(attrs, "href") do
      nil -> label
      href -> "[#{label}](<#{destination(href)}>)"
    end
  end

  defp render({"img", attrs, _}),
    do: "![#{escape(attr(attrs, "alt") || "")}](<#{destination(attr(attrs, "src") || "")}>)"

  defp render({"iframe", attrs, _}),
    do: block("[Video](<#{destination(attr(attrs, "src") || "")}>)")

  defp render({"code", _, children}) do
    text = plain(children)
    fence = fence(text, 1)

    padding =
      if String.starts_with?(text, ["`", " "]) or String.ends_with?(text, ["`", " "]),
        do: " ",
        else: ""

    fence <> padding <> text <> padding <> fence
  end

  defp render({"pre", _, children}) do
    text = plain(children)
    fence = fence(text, 3)
    block(fence <> "\n" <> String.trim_trailing(text, "\n") <> "\n" <> fence)
  end

  defp render({"blockquote", _, children}) do
    children
    |> render()
    |> String.trim()
    |> String.split("\n")
    |> Enum.map_join("\n", &("> " <> &1))
    |> block()
  end

  defp render({tag, _, children}) when tag in ~w(h1 h2 h3 h4 h5 h6),
    do:
      block(
        String.duplicate("#", String.to_integer(String.last(tag))) <>
          " " <> String.trim(render(children))
      )

  defp render({tag, attrs, children}) when tag in ~w(ul ol) do
    start =
      case Integer.parse(attr(attrs, "start") || "1") do
        {number, ""} -> number
        _ -> 1
      end

    children
    |> Enum.filter(&match?({"li", _, _}, &1))
    |> Enum.with_index(start)
    |> Enum.map_join("\n", fn {{"li", attrs, content}, index} ->
      marker = if tag == "ol", do: "#{index}. ", else: "- "
      task = task_prefix(attrs, content)
      body = content |> without_checkbox() |> render() |> String.trim()
      [first | rest] = String.split(body, "\n")
      indent = String.duplicate(" ", String.length(marker))

      marker <>
        task <>
        first <> Enum.map_join(rest, "", &("\n" <> if(&1 == "", do: "", else: indent <> &1)))
    end)
    |> block()
  end

  defp render({_tag, _attrs, children}), do: render(children)

  defp append_break(result, chunk) do
    if String.ends_with?(result, "  \n"),
      do: String.trim_trailing(result) <> "\n\n",
      else: String.trim_trailing(result, " ") <> chunk
  end

  defp adjacent_lists?({"ul", left, _}, {"ul", right, _}),
    do: attr(left, "data-task-list") == attr(right, "data-task-list")

  defp adjacent_lists?(_, _), do: false

  defp render_context({tag, _, children} = node, _previous, next) when tag in ~w(strong b em i) do
    last = children |> plain() |> String.trim() |> String.last()
    first = if next, do: next |> render() |> String.first(), else: nil

    if last && first && Regex.match?(~r/[\p{P}\p{S}]/u, last) &&
         Regex.match?(~r/[\p{L}\p{N}]/u, first),
       do: "<#{tag}>" <> render(children) <> "</#{tag}>",
       else: render(node)
  end

  defp render_context(node, _previous, _next), do: render(node)

  defp task_prefix(attrs, children) do
    case task_state(attrs, children) do
      nil -> ""
      true -> "[x] "
      false -> "[ ] "
    end
  end

  defp task_state(attrs, children) do
    inputs =
      Enum.flat_map(children, fn
        {"input", attrs, _} = input -> if attr(attrs, "type") == "checkbox", do: [input], else: []
        {tag, _, _} = node when tag in ~w(p label) -> Floki.find([node], "input[type=checkbox]")
        _ -> []
      end)

    cond do
      attr(attrs, "data-type") == "taskItem" ->
        attr(attrs, "data-checked") == "true"

      inputs != [] ->
        Enum.any?(inputs, fn {_, attrs, _} -> List.keymember?(attrs, "checked", 0) end)

      true ->
        nil
    end
  end

  defp without_checkbox(nodes) do
    Enum.flat_map(nodes, fn
      {tag, _, _} when tag in ~w(label input) -> []
      {tag, attrs, children} -> [{tag, attrs, without_checkbox(children)}]
      node -> [node]
    end)
  end

  defp editor_node({tag, attrs, children}) do
    children = Enum.map(children, &editor_node/1)
    editor_element(tag, attrs, children)
  end

  defp editor_node(node), do: node

  defp editor_element("li", attrs, children) do
    case task_state(attrs, children) do
      nil ->
        {"li", attrs, children}

      checked ->
        input_attrs =
          [{"type", "checkbox"}] ++ if(checked, do: [{"checked", "checked"}], else: [])

        content = without_checkbox(children)

        content =
          if Enum.any?(content, &match?({"p", _, _}, &1)), do: content, else: [{"p", [], content}]

        {"li", [{"data-type", "taskItem"}, {"data-checked", to_string(checked)}],
         [{"label", [], [{"input", input_attrs, []}, {"span", [], []}]}, {"div", [], content}]}
    end
  end

  defp editor_element("ul", attrs, children) do
    task? =
      Enum.any?(children, fn
        {"li", attrs, _} -> attr(attrs, "data-type") == "taskItem"
        _ -> false
      end)

    attrs = if task?, do: [{"data-task-list", "true"}, {"data-type", "taskList"}], else: attrs
    {"ul", attrs, children}
  end

  defp editor_element("del", attrs, children), do: {"s", attrs, children}
  defp editor_element(tag, attrs, children), do: {tag, attrs, children}

  defp block(text) do
    if String.trim(text) == "", do: "", else: "\n\n" <> String.trim(text) <> "\n\n"
  end

  defp wrap(text, marker) do
    core = String.trim(text)

    if core == "",
      do: text,
      else: String.replace(text, core, marker <> core <> marker, global: false)
  end

  defp escape(text) do
    text
    |> String.replace(~r/([\\`*_{}\[\]<>#!|~])/, "\\\\\\1")
    |> String.replace(~r/^(\s*)([-+=])(?=\s)/m, "\\1\\\\\\2")
    |> String.replace(~r/^(\s*\d+)\.(?=\s)/m, "\\1\\\\.")
  end

  defp destination(url),
    do: URI.encode(url, &(&1 in ~c":/?#[]@!$&'()*+,;=%" or URI.char_unreserved?(&1)))

  defp attr(attrs, key), do: attrs |> List.keyfind(key, 0, {key, nil}) |> elem(1)
  defp plain(nodes), do: Floki.text(nodes, sep: "")

  defp fence(text, minimum) do
    longest =
      ~r/`+/
      |> Regex.scan(text)
      |> Enum.map(fn [run] -> String.length(run) end)
      |> Enum.max(fn -> 0 end)

    String.duplicate("`", max(minimum, longest + 1))
  end
end
