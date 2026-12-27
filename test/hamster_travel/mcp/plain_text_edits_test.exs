defmodule HamsterTravel.Mcp.PlainTextEditsTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Mcp.PlainTextEdits

  test "literal edits preserve whitespace, characters and source links" do
    text = "Часы: 10–18\nA < B & C.\nhttps://example.com/"
    assert {:ok, edited} = PlainTextEdits.apply(text, "A < B & C.", "A > C.")
    assert edited == "Часы: 10–18\nA > C.\nhttps://example.com/"

    assert {:ok, edited <> "\n\nTry the garden."} ==
             PlainTextEdits.apply(edited, "", "Try the garden.")

    assert {:ok, "First comment"} == PlainTextEdits.apply("", "", "First comment")
  end

  test "missing, repeated and overlapping excerpts require a fresh exact edit" do
    for {text, find} <- [{"Cafe", "Restaurant"}, {"Cafe Cafe", "Cafe"}, {"aaa", "aa"}] do
      assert {:error, "text_edit_conflict", _} = PlainTextEdits.apply(text, find, "Other")
    end
  end
end
