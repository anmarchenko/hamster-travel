defmodule HamsterTravel.Mcp.MarkdownTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Mcp.{Markdown, MarkdownEdits, MarkdownSource}

  @fixtures ~w(todo bullets numbered bold literal_numbers legacy_breaks)
  @root Path.expand("../../fixtures/mcp_markdown", __DIR__)

  for name <- @fixtures do
    @tag fixture: name
    test "real #{name} note converts HTML to the expected Markdown" do
      name = unquote(name)
      assert Markdown.to_markdown(fixture(name, ".html")) == fixture(name, ".md")
    end

    test "real #{name} Markdown converts to the expected editor HTML" do
      name = unquote(name)
      assert Markdown.to_html(fixture(name, ".md")) == fixture(name, ".rendered.html")
    end

    test "real #{name} note round trip preserves text, links, emphasis and checkbox states" do
      original = fixture(unquote(name), ".html")
      markdown = Markdown.to_markdown(original)
      restored = Markdown.to_html(markdown)

      assert facts(restored) == facts(original)
      assert Markdown.to_markdown(restored) == markdown
    end
  end

  test "nested lists and mixed checked states survive both directions" do
    markdown = "- Parent\n  - Child **bold**\n\n- [x] Done\n- [ ] Later"
    html = Markdown.to_html(markdown)
    assert Floki.find(Floki.parse_fragment!(html), "ul ul li") != []
    assert html =~ ~s(data-checked="true")
    assert html =~ ~s(data-checked="false")
    assert Markdown.to_markdown(html) |> Markdown.to_html() |> facts() == facts(html)
  end

  test "code punctuation, hard breaks, headings, quotes, underline and strike survive" do
    markdown =
      "# Heading\n\n> **Bold**, *italic*, ~~gone~~ and <u>underlined</u>\n\n`a * b`\n\n```\na < b\n\n  c\n```\n\nLine  \nNext"

    html = Markdown.to_html(markdown)
    assert html =~ "<h1>Heading</h1>"
    assert html =~ "<s>gone</s>"
    assert html =~ "<u>underlined</u>"
    assert html =~ "<code>a * b</code>"
    assert html =~ "<blockquote>"

    assert html |> Floki.parse_fragment!() |> Floki.find("pre code") |> Floki.text(sep: "") ==
             "a < b\n\n  c\n"

    assert Markdown.to_markdown(html) |> Markdown.to_html() |> facts() == facts(html)
  end

  test "HTML and Markdown injection is sanitized without executing or keeping dangerous URLs" do
    markdown =
      "[bad](javascript:alert%281%29)\n\n<img src=x onerror=alert(1)>\n\n<script>alert(1)</script>"

    html = Markdown.to_html(markdown)
    refute html =~ "javascript:"
    refute html =~ "onerror"
    refute html =~ "<script"
  end

  test "real checklist can be appended without rewriting any existing HTML" do
    original = fixture("todo", ".html")
    assert {:ok, edited} = MarkdownEdits.apply(original, "", "- [ ] Bring water")
    assert String.starts_with?(edited, original)
    assert Markdown.to_markdown(edited) =~ "- [ ] Bring water"
    assert length(Floki.find(Floki.parse_fragment!(edited), ~s(li[data-checked="true"]))) == 8
  end

  test "a Markdown todo edit changes checked state and retains unrelated real-note content" do
    original = fixture("todo", ".html")

    assert {:ok, edited} =
             MarkdownEdits.apply(original, "- [x] Регистрация въезда", "- [ ] Регистрация въезда")

    original_facts = facts(original)
    edited_facts = facts(edited)
    assert edited_facts.text == original_facts.text
    assert edited_facts.links == original_facts.links
    assert hd(edited_facts.tasks) == false
    assert Enum.drop(edited_facts.tasks, 1) == Enum.drop(original_facts.tasks, 1)
  end

  test "formatting replacement regenerates only the affected block and preserves other HTML bytes" do
    prefix = ~s(<p class="keep">Read <a href="https://example.com" rel="nofollow">this</a></p>)
    suffix = ~s(<p class="also-keep"><u>Other details</u></p>)
    original = prefix <> "<p><strong>Old title</strong></p>" <> suffix
    assert {:ok, edited} = MarkdownEdits.apply(original, "**Old title**", "*New title*")
    assert edited == prefix <> "<p><em>New title</em></p>" <> suffix
  end

  test "source blocks retain quoted angle brackets, comments, whitespace and void nodes" do
    html = ~s( <p title="a > b">One<br>Two</p><!-- comment --><ul><li>Three</li></ul> )
    assert Enum.join(MarkdownSource.blocks(html)) == html
    assert length(MarkdownSource.blocks(html)) == 3
  end

  test "ambiguous and overlapping Markdown matches reject without changing data" do
    for find <- ["absent", "aa"] do
      assert {:error, "text_edit_conflict", _} = MarkdownEdits.apply("<p>aaa</p>", find, "new")
    end
  end

  defp fixture(name, extension), do: File.read!(Path.join(@root, name <> extension))

  defp facts(html) do
    tree = Floki.parse_fragment!(html)

    %{
      text: text(tree),
      links:
        tree
        |> Floki.find("a[href]")
        |> Enum.map(fn node ->
          {_, attrs, _} = node
          {"href", href} = List.keyfind(attrs, "href", 0)
          {URI.decode(href), text([node])}
        end),
      bold: tree |> Floki.find("strong, b") |> Enum.map(&text([&1])),
      italic: tree |> Floki.find("em, i") |> Enum.map(&text([&1])),
      tasks:
        tree
        |> Floki.find(~s(li[data-type="taskItem"]))
        |> Enum.map(fn {_, attrs, _} ->
          List.keyfind(attrs, "data-checked", 0) == {"data-checked", "true"}
        end)
    }
  end

  defp text(tree), do: tree |> Floki.text(sep: "") |> String.replace(~r/\s/u, "")
end
