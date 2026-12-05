defmodule MarkdownCorpusAudit do
  @moduledoc false

  alias HamsterTravel.Mcp.Markdown
  alias HamsterTravel.Planning.Note
  alias HamsterTravel.Repo

  def run do
    unless Mix.env() == :dev and Repo.config()[:database] == "hamster_travel_dev",
      do: raise("This read-only audit requires hamster_travel_dev")

    {:ok, _} = Application.ensure_all_started(:ecto_sql)
    {:ok, _} = Application.ensure_all_started(:postgrex)
    {:ok, _} = Repo.start_link()
    notes = Repo.all(Note) |> Enum.filter(&(&1.text not in [nil, ""]))

    results =
      Enum.map(notes, fn note ->
        markdown = Markdown.to_markdown(note.text)
        restored = Markdown.to_html(markdown)

        %{
          id: note.id,
          stable: Markdown.to_markdown(restored) == markdown,
          preserved: facts(note.text) == facts(restored)
        }
      end)

    original = Map.new(notes, &{&1.id, &1.text})
    current = Repo.all(Note) |> Map.new(&{&1.id, &1.text}) |> Map.take(Map.keys(original))
    failures = Enum.reject(results, &(&1.stable and &1.preserved))

    IO.puts(
      Jason.encode!(%{
        notes: length(notes),
        stable: Enum.count(results, & &1.stable),
        preserved: Enum.count(results, & &1.preserved),
        originals_unchanged: original == current,
        failures: failures
      })
    )

    if failures != [] or original != current, do: raise("Markdown corpus audit failed")
  end

  defp facts(html) do
    tree = Floki.parse_fragment!(html)

    links =
      tree
      |> Floki.find("a[href]")
      |> Enum.map(fn node ->
        {_, attrs, _} = node
        {"href", href} = List.keyfind(attrs, "href", 0)
        {URI.decode(href), text([node])}
      end)

    tasks =
      tree
      |> Floki.find(~s(li[data-type="taskItem"]))
      |> Enum.map(fn {_, attrs, _} ->
        List.keyfind(attrs, "data-checked", 0) == {"data-checked", "true"}
      end)

    {text(tree), links, tasks, Enum.map(Floki.find(tree, "strong, b"), &text([&1])),
     Enum.map(Floki.find(tree, "em, i"), &text([&1]))}
  end

  defp text(tree), do: tree |> Floki.text(sep: "") |> String.replace(~r/\s/u, "")
end

MarkdownCorpusAudit.run()
