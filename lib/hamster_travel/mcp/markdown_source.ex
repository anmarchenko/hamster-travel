defmodule HamsterTravel.Mcp.MarkdownSource do
  @moduledoc false

  @tags ~r/<!--.*?-->|<\/?[a-zA-Z](?:[^>"']|"[^"]*"|'[^']*')*>/s
  @void ~w(area base br col embed hr img input link meta param source track wbr)

  # Retain exact original bytes outside edited top-level blocks. Floki still performs
  # all semantic HTML parsing; this scanner only locates balanced source boundaries.
  @spec blocks(String.t()) :: [String.t()]
  def blocks(html) do
    {_stack, _start, cursor, ranges} =
      @tags
      |> Regex.scan(html, return: :index)
      |> Enum.reduce({[], 0, 0, []}, fn [{offset, length}], state ->
        token = binary_part(html, offset, length)
        scan(token, offset, offset + length, state)
      end)

    ranges = if cursor < byte_size(html), do: [{cursor, byte_size(html)} | ranges], else: ranges

    parts =
      ranges
      |> Enum.reverse()
      |> Enum.map(fn {first, last} -> binary_part(html, first, last - first) end)

    if Enum.join(parts) == html, do: parts, else: [html]
  end

  defp scan("<!--" <> _, _offset, _last, state), do: state

  defp scan(token, _offset, last, {stack, first, cursor, ranges}) do
    [_, tag] = Regex.run(~r/^<\/?([a-zA-Z0-9]+)/, token)
    tag = String.downcase(tag)
    closing? = String.starts_with?(token, "</")
    singleton? = tag in @void or String.ends_with?(token, "/>")
    first = if stack == [], do: cursor, else: first
    stack = next_stack(stack, tag, closing?, singleton?)

    if stack == [] do
      {[], last, last, [{first, last} | ranges]}
    else
      {stack, first, cursor, ranges}
    end
  end

  defp next_stack([tag | rest], tag, true, _singleton?), do: rest
  defp next_stack(stack, _tag, true, _singleton?), do: stack
  defp next_stack(stack, _tag, false, true), do: stack
  defp next_stack(stack, tag, false, false), do: [tag | stack]
end
