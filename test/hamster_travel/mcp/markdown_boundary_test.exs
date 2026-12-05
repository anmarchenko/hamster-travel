defmodule HamsterTravel.Mcp.MarkdownBoundaryTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import Phoenix.LiveViewTest

  alias HamsterTravel.Mcp
  alias HamsterTravel.Mcp.{Markdown, Records}
  alias HamsterTravel.Planning
  alias HamsterTravelWeb.CoreComponents

  @scopes ~w(travel:read travel:write)
  @todo File.read!(Path.expand("../../fixtures/mcp_markdown/todo.html", __DIR__))

  setup do
    %{user: user_fixture()}
  end

  test "Markdown prose is stored as HTML, read as Markdown and rendered with formatting", %{
    user: user
  } do
    body =
      "# Before departure\n\n**Important** and *useful*.\n\n- [x] Book hotel\n- [ ] Check passports\n\n1. Pack\n2. Leave"

    {:ok, result} =
      create(user, [%{"type" => "note", "data" => %{"title" => "Checklist", "text" => body}}])

    saved = hd(Planning.get_trip!(result.trip_id).notes)
    assert saved.text =~ "<strong>Important</strong>"
    assert saved.text =~ ~s(data-checked="true")
    assert saved.text =~ ~s(data-checked="false")

    {:ok, full} = read(user, result.trip_id, "full")
    markdown = hd(full.notes.items).text
    assert markdown =~ "# Before departure"
    assert markdown =~ "**Important** and *useful*."
    assert markdown =~ "- [x] Book hotel"
    assert markdown =~ "- [ ] Check passports"
    refute markdown =~ "<p>"
    assert full.revision == result.revision
    assert full.revision == Records.revision(Planning.get_trip!(result.trip_id))

    {:ok, summary} = read(user, result.trip_id, "summary")
    refute Map.has_key?(hd(summary.notes.items), :text)
    assert summary.revision == full.revision

    rendered = render_component(&CoreComponents.formatted_text/1, text: saved.text)
    assert rendered =~ "<h1>Before departure</h1>"
    assert rendered =~ "<ol>"
    assert rendered =~ ~s(data-task-list="true")
    assert rendered =~ ~s(type="checkbox")
  end

  test "activity descriptions and accommodation notes share the Markdown boundary", %{user: user} do
    {:ok, result} =
      create(user, [
        %{
          "type" => "activity",
          "data" => %{
            "name" => "Museum",
            "day_index" => 0,
            "description" => "**Tickets**\n\n- Bring water"
          }
        },
        %{
          "type" => "accommodation",
          "data" => %{
            "name" => "Hotel",
            "start_day" => 0,
            "end_day" => 1,
            "note" => "*Quiet room*"
          }
        }
      ])

    {:ok, full} =
      Mcp.call(user, @scopes, "get_trip", %{
        "trip_id" => result.trip_id,
        "sections" => ["activities", "accommodations"],
        "detail" => "full"
      })

    assert hd(full.activities.items).description == "**Tickets**\n\n- Bring water"
    assert hd(full.accommodations.items).note == "*Quiet room*"

    assert hd(Planning.get_trip!(result.trip_id).activities).description =~
             "<strong>Tickets</strong>"
  end

  test "an unchanged Markdown echo and appends preserve the real checklist's existing HTML", %{
    user: user
  } do
    {:ok, result} = create(user, [])

    {:ok, note} =
      Planning.create_note(Planning.get_trip!(result.trip_id), %{title: "Real TODO", text: @todo})

    {:ok, full} = read(user, result.trip_id, "full")
    current = %{trip_id: result.trip_id, revision: full.revision}
    markdown = hd(full.notes.items).text

    assert {:ok, unchanged} =
             patch_trip(user, current, [
               %{"type" => "note", "id" => note.id, "data" => %{"text" => markdown}}
             ])

    assert Planning.get_note!(note.id).text == @todo

    assert {:ok, _} =
             patch_trip(user, unchanged, [
               %{
                 "type" => "note",
                 "id" => note.id,
                 "data" => %{},
                 "text_edits" => [
                   %{"field" => "text", "find" => "", "replace" => "- [ ] Bring water"}
                 ]
               }
             ])

    saved = Planning.get_note!(note.id).text
    assert String.starts_with?(saved, @todo)
    assert Markdown.to_markdown(saved) =~ "- [ ] Bring water"
  end

  test "MCP targets Markdown todo state while preserving other tasks and the linked budget", %{
    user: user
  } do
    {:ok, result} =
      create(user, [
        %{
          "type" => "note",
          "data" => %{"title" => "Tasks", "text" => "- [ ] Passport\n- [x] Hotel"}
        },
        %{
          "type" => "activity",
          "data" => %{
            "name" => "Museum",
            "day_index" => 0,
            "cost" => %{"amount" => "10", "currency" => "USD"}
          }
        }
      ])

    [note, activity] = result.results
    before_cost = Planning.get_activity!(activity.id).expense

    assert {:ok, changed} =
             patch_trip(user, result, [
               %{
                 "type" => "note",
                 "id" => note.id,
                 "data" => %{},
                 "text_edits" => [
                   %{"field" => "text", "find" => "- [ ] Passport", "replace" => "- [x] Passport"}
                 ]
               }
             ])

    {:ok, full} = read(user, result.trip_id, "full")
    assert hd(full.notes.items).text == "- [x] Passport\n- [x] Hotel"
    assert full.revision == changed.revision
    assert Planning.get_activity!(activity.id).expense == before_cost
  end

  test "Markdown separator edits and multibyte excerpts do not raise or truncate prose" do
    html = "<p>Первый</p><p>Второй</p>"
    assert {:ok, edited} = HamsterTravel.Mcp.MarkdownEdits.apply(html, "\n\n", " ")
    assert Markdown.to_markdown(edited) == "Первый Второй"
  end

  test "formatting changes invalidate revisions even when the Markdown projection stays identical",
       %{user: user} do
    {:ok, result} = create(user, [])

    {:ok, note} =
      Planning.create_note(Planning.get_trip!(result.trip_id), %{
        title: "Guide",
        text: ~s(<p class="old">Guide</p>)
      })

    {:ok, before} = read(user, result.trip_id, "full")
    {:ok, _} = Planning.update_note(note, %{text: ~s(<p class="new">Guide</p>)})
    {:ok, after_read} = read(user, result.trip_id, "full")
    assert before.notes.items == after_read.notes.items
    refute before.revision == after_read.revision

    assert {:error, %{code: "revision_conflict"}} =
             patch_trip(user, %{trip_id: result.trip_id, revision: before.revision}, [])
  end

  defp create(user, items),
    do:
      Mcp.call(user, @scopes, "create_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip" => %{"name" => "Markdown", "duration" => 2},
        "items" => items
      })

  defp read(user, trip, detail),
    do:
      Mcp.call(user, @scopes, "get_trip", %{
        "trip_id" => trip,
        "sections" => ["notes"],
        "detail" => detail
      })

  defp patch_trip(user, result, items),
    do:
      Mcp.call(user, @scopes, "update_trip", %{
        "request_id" => Ecto.UUID.generate(),
        "trip_id" => result.trip_id,
        "expected_revision" => result.revision,
        "items" => items
      })
end
