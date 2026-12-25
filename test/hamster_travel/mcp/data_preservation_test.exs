defmodule HamsterTravel.Mcp.DataPreservationTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Mcp
  alias HamsterTravel.Mcp.{Markdown, Records}
  alias HamsterTravel.Planning

  @scopes ~w(travel:read travel:write)

  setup do
    %{user: user_fixture()}
  end

  defp call(user, name, args), do: Mcp.call(user, @scopes, name, args)
  defp request, do: Ecto.UUID.generate()

  defp create(user, items) do
    call(user, "create_trip", %{
      "request_id" => request(),
      "trip" => %{"name" => "Preservation", "duration" => 3, "currency" => "EUR"},
      "items" => items
    })
  end

  defp edit(result, extra) do
    Map.merge(
      %{
        "request_id" => request(),
        "trip_id" => result.trip_id,
        "expected_revision" => result.revision
      },
      extra
    )
  end

  defp item(type, data), do: %{"type" => type, "data" => data}
  defp patch(type, id, data), do: %{"type" => type, "id" => id, "data" => data}
  defp cost(amount, currency), do: %{"amount" => amount, "currency" => currency}

  test "activity and note patches preserve omitted content, expenses, and siblings", %{user: user} do
    {:ok, first} =
      create(user, [
        item("activity", %{
          "name" => "Museum",
          "day_index" => 0,
          "description" => "<p>Complete guide</p>",
          "address" => "Long street 12",
          "link" => "https://example.com/museum",
          "cost" => cost("12", "USD")
        }),
        item("activity", %{"name" => "Sibling", "day_index" => 0, "description" => "Keep sibling"}),
        item("note", %{"title" => "Guide", "text" => "<p>Complete note</p>"}),
        item("note", %{"title" => "Sibling note", "text" => "Keep note"})
      ])

    [activity, sibling, note, sibling_note] = first.results
    before = Planning.get_trip!(first.trip_id)
    original_activity = Enum.find(before.activities, &(&1.id == activity.id))

    {:ok, updated} =
      call(
        user,
        "update_trip",
        edit(first, %{
          "items" => [
            patch("activity", activity.id, %{
              "name" => "Gallery",
              "priority" => 3,
              "day_index" => 1
            }),
            patch("note", note.id, %{"title" => "Updated guide", "position" => 1})
          ]
        })
      )

    trip = Planning.get_trip!(updated.trip_id)
    saved = Enum.find(trip.activities, &(&1.id == activity.id))
    assert {saved.name, saved.priority, saved.day_index} == {"Gallery", 3, 1}

    assert {saved.description, saved.location.address, saved.link} ==
             {original_activity.description, original_activity.location.address,
              original_activity.link}

    assert saved.expense.id == original_activity.expense.id
    assert Money.equal?(saved.expense.price, original_activity.expense.price)
    assert Enum.find(trip.activities, &(&1.id == sibling.id)).description == "<p>Keep sibling</p>"
    assert Enum.find(trip.notes, &(&1.id == note.id)).text == "<p>Complete note</p>"
    assert Enum.find(trip.notes, &(&1.id == sibling_note.id)).text == "<p>Keep note</p>"
  end

  test "accommodation, transfer and day expense patches preserve omitted prose and costs", %{
    user: user
  } do
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")

    {:ok, first} =
      create(user, [
        item("accommodation", %{
          "name" => "Hotel",
          "start_day" => 0,
          "end_day" => 2,
          "note" => "Quiet room",
          "address" => "Hotel address",
          "link" => "https://example.com/hotel",
          "cost" => cost("25", "USD")
        }),
        item("transfer", %{
          "transport_mode" => "train",
          "departure_city_id" => berlin.id,
          "arrival_city_id" => hamburg.id,
          "departure_time" => "08:00",
          "arrival_time" => "10:00",
          "day_index" => 0,
          "note" => "Platform details",
          "cost" => cost("30", "USD")
        }),
        item("day_expense", %{
          "name" => "Metro",
          "day_index" => 0,
          "link" => "https://example.com/metro",
          "cost" => cost("5", "USD")
        })
      ])

    [stay, transfer, day] = first.results
    before = Planning.get_trip!(first.trip_id)

    {:ok, _} =
      call(
        user,
        "update_trip",
        edit(first, %{
          "items" => [
            patch("accommodation", stay.id, %{"name" => "Hotel renamed"}),
            patch("transfer", transfer.id, %{"day_index" => 1}),
            patch("day_expense", day.id, %{"name" => "Transit"})
          ]
        })
      )

    after_trip = Planning.get_trip!(first.trip_id)

    for section <- [:accommodations, :transfers, :day_expenses] do
      old = hd(Map.fetch!(before, section))
      saved = hd(Map.fetch!(after_trip, section))
      assert saved.expense.id == old.expense.id
      assert Money.equal?(saved.expense.price, old.expense.price)

      for field <-
            (case section do
               :accommodations -> [:note, :location, :link]
               :transfers -> [:note]
               :day_expenses -> [:link]
             end),
          do: assert(Map.fetch!(saved, field) == Map.fetch!(old, field))
    end
  end

  test "amount-only cost patches preserve linked expense currency", %{user: user} do
    {:ok, first} =
      create(user, [
        item("activity", %{"name" => "Museum", "day_index" => 0, "cost" => cost("10", "USD")})
      ])

    id = hd(first.results).id
    original = Planning.get_activity!(id).expense

    {:ok, updated} =
      call(
        user,
        "update_trip",
        edit(first, %{"items" => [patch("activity", id, %{"cost" => %{"amount" => "15"}})]})
      )

    saved = Planning.get_activity!(id).expense
    assert saved.id == original.id
    assert Money.equal?(saved.price, Money.new(:USD, "15"))

    {:ok, _} =
      call(
        user,
        "update_trip",
        edit(updated, %{"items" => [patch("activity", id, %{"cost" => cost("20", "GBP")})]})
      )

    assert Money.equal?(Planning.get_activity!(id).expense.price, Money.new(:GBP, "20"))
  end

  test "amount-only cost patches preserve standalone expense currency", %{user: user} do
    {:ok, first} =
      create(user, [item("expense", %{"name" => "Insurance", "cost" => cost("10", "USD")})])

    id = hd(first.results).id

    {:ok, updated} =
      call(
        user,
        "update_trip",
        edit(first, %{"items" => [patch("expense", id, %{"cost" => %{"amount" => "15"}})]})
      )

    assert Money.equal?(Planning.get_expense!(id).price, Money.new(:USD, "15"))

    {:ok, _} =
      call(
        user,
        "update_trip",
        edit(updated, %{"items" => [patch("expense", id, %{"cost" => cost("20", "GBP")})]})
      )

    assert Money.equal?(Planning.get_expense!(id).price, Money.new(:GBP, "20"))
  end

  test "explicit cost currency changes apply to linked and standalone expenses", %{user: user} do
    {:ok, first} =
      create(user, [
        item("activity", %{"name" => "Museum", "day_index" => 0, "cost" => cost("10", "USD")}),
        item("expense", %{"name" => "Insurance", "cost" => cost("10", "USD")})
      ])

    [activity, expense] = first.results

    {:ok, _} =
      call(
        user,
        "update_trip",
        edit(first, %{
          "items" => [
            patch("activity", activity.id, %{"cost" => cost("20", "GBP")}),
            patch("expense", expense.id, %{"cost" => cost("30", "GBP")})
          ]
        })
      )

    assert Money.equal?(Planning.get_activity!(activity.id).expense.price, Money.new(:GBP, "20"))
    assert Money.equal?(Planning.get_expense!(expense.id).price, Money.new(:GBP, "30"))
  end

  test "invalid nested fields and nulls are rejected without writes", %{user: user} do
    {:ok, first} =
      create(user, [
        item("activity", %{
          "name" => "Museum",
          "day_index" => 0,
          "description" => "Keep",
          "cost" => cost("10", "USD")
        })
      ])

    id = hd(first.results).id

    for data <- [
          %{"cost" => nil},
          %{"cost" => %{"amount" => nil}},
          %{"cost" => %{"amount" => "broken"}},
          %{"cost" => %{"amount" => "12", "id" => 1}},
          %{"expense" => %{"id" => 1}},
          %{"description" => nil}
        ] do
      assert {:error, _} =
               call(
                 user,
                 "update_trip",
                 edit(first, %{
                   "trip" => %{"name" => "Changed"},
                   "items" => [patch("activity", id, data)]
                 })
               )

      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    end
  end

  test "failed batches roll back metadata, prose, cost and deletions without broadcasts", %{
    user: user
  } do
    {:ok, first} =
      create(user, [
        item("activity", %{
          "name" => "Museum",
          "day_index" => 0,
          "description" => "Keep",
          "cost" => cost("10", "USD")
        }),
        item("note", %{"title" => "Guide", "text" => "Keep guide"})
      ])

    [activity, note] = first.results
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{first.trip_id}")

    assert {:error, _} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "trip" => %{"name" => "Changed"},
                 "items" => [
                   Map.put(
                     patch("activity", activity.id, %{"cost" => cost("20", "GBP")}),
                     "text_edits",
                     [%{"field" => "description", "find" => "Keep", "replace" => "Changed"}]
                   ),
                   patch("note", note.id, %{"title" => "Changed"}),
                   item("activity", %{"name" => "Outside", "day_index" => 8})
                 ]
               })
             )

    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision

    assert {:error, _} =
             call(
               user,
               "delete_trip_items",
               edit(first, %{
                 "items" => [
                   %{"type" => "activity", "id" => activity.id, "delete_cost" => true},
                   %{"type" => "note", "id" => 2_000_000_000}
                 ]
               })
             )

    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    refute_received {_, _}
  end

  test "shortening a trip rejects spanning destinations and stays without changing ranges or budget",
       %{user: user} do
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

    {:ok, first} =
      create(user, [
        item("destination", %{"city_id" => berlin.id, "start_day" => 0, "end_day" => 2}),
        item("accommodation", %{
          "name" => "Hotel",
          "start_day" => 0,
          "end_day" => 2,
          "cost" => cost("30", "USD")
        })
      ])

    before = Planning.get_trip!(first.trip_id)

    assert {:error, %{code: "invalid_arguments"}} =
             call(user, "update_trip", edit(first, %{"trip" => %{"duration" => 2}}))

    after_trip = Planning.get_trip!(first.trip_id)
    assert after_trip.duration == 3
    assert hd(after_trip.destinations).end_day == 2
    assert hd(after_trip.accommodations).end_day == 1
    assert Records.revision(after_trip) == Records.revision(before)
    assert after_trip.budget_categories == before.budget_categories
  end

  defp text_patch(type, id, edits) do
    Map.put(patch(type, id, %{}), "text_edits", edits)
  end

  defp text_edit(field, find, replace),
    do: %{"field" => field, "find" => find, "replace" => replace}

  test "raw rich text replacement requires a surgical edit while unchanged and empty bodies work",
       %{user: user} do
    {:ok, first} =
      create(user, [
        item("note", %{"title" => "Guide", "text" => "Complete note"}),
        item("activity", %{
          "name" => "Museum",
          "day_index" => 0,
          "description" => "Complete description"
        }),
        item("accommodation", %{
          "name" => "Stay",
          "start_day" => 0,
          "end_day" => 1,
          "note" => "Complete note"
        }),
        item("note", %{"title" => "Empty"})
      ])

    [note, activity, stay, empty] = first.results

    for {type, id, field} <- [
          {"note", note.id, "text"},
          {"activity", activity.id, "description"},
          {"accommodation", stay.id, "note"}
        ],
        value <- ["fragment", ""] do
      assert {:error, %{code: "text_edit_required"}} =
               call(
                 user,
                 "update_trip",
                 edit(first, %{"items" => [patch(type, id, %{field => value})]})
               )

      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    end

    assert {:ok, updated} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "items" => [
                   patch("note", note.id, %{"text" => "Complete note"}),
                   patch("note", empty.id, %{"text" => "First body"}),
                   item("note", %{"title" => "New", "text" => "New body"})
                 ]
               })
             )

    trip = Planning.get_trip!(updated.trip_id)
    assert Enum.find(trip.notes, &(&1.id == note.id)).text == "<p>Complete note</p>"
    assert Enum.find(trip.notes, &(&1.id == empty.id)).text == "<p>First body</p>"
    assert Enum.any?(trip.notes, &(&1.text == "<p>New body</p>"))
  end

  test "sequential edits replace a slice, append sanitized content, and preserve the surrounding text",
       %{user: user} do
    {:ok, first} =
      create(user, [item("note", %{"title" => "Guide", "text" => "<p>Before old after</p>"})])

    id = hd(first.results).id

    edits = [
      text_edit("text", "old", "new"),
      text_edit("text", "new", "fresh"),
      text_edit("text", "", "<p>Added</p><script>alert(1)</script>")
    ]

    assert {:ok, _} =
             call(user, "update_trip", edit(first, %{"items" => [text_patch("note", id, edits)]}))

    text = hd(Planning.get_trip!(first.trip_id).notes).text
    assert text =~ "<p>Before fresh after</p>"
    assert text =~ "<p>Added</p>"
    refute text =~ "<script"
  end

  test "missing or repeated text match conflicts and rolls back earlier batch edits", %{
    user: user
  } do
    {:ok, first} =
      create(user, [
        item("note", %{"title" => "First", "text" => "Unique original"}),
        item("note", %{"title" => "Second", "text" => "repeat and repeat"})
      ])

    [first_note, second_note] = first.results

    for find <- ["absent", "repeat"] do
      args =
        edit(first, %{
          "trip" => %{"name" => "Changed"},
          "items" => [
            text_patch("note", first_note.id, [text_edit("text", "Unique", "Changed")]),
            text_patch("note", second_note.id, [text_edit("text", find, "replacement")])
          ]
        })

      assert {:error, %{code: "text_edit_conflict"}} = call(user, "update_trip", args)
      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    end
  end

  test "invalid text edit targets, new items, and simultaneous raw field changes are rejected", %{
    user: user
  } do
    {:ok, first} = create(user, [item("note", %{"title" => "Guide", "text" => "Full body"})])
    id = hd(first.results).id

    invalid_items = [
      text_patch("note", id, [text_edit("title", "Guide", "New")]),
      Map.put(item("note", %{"title" => "New"}), "text_edits", [text_edit("text", "", "Body")]),
      Map.put(patch("note", id, %{"text" => "Full body"}), "text_edits", [
        text_edit("text", "", "More")
      ])
    ]

    for invalid <- invalid_items do
      assert {:error, %{code: "invalid_arguments"}} =
               call(user, "update_trip", edit(first, %{"items" => [invalid]}))

      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    end
  end

  test "dry run and retry never append a text edit twice", %{user: user} do
    {:ok, first} = create(user, [item("note", %{"title" => "Guide", "text" => "Start"})])
    id = hd(first.results).id
    args = edit(first, %{"items" => [text_patch("note", id, [text_edit("text", "", " plus")])]})
    assert {:ok, %{dry_run: true}} = call(user, "update_trip", Map.put(args, "dry_run", true))
    assert hd(Planning.get_trip!(first.trip_id).notes).text == "<p>Start</p>"
    assert {:ok, result} = call(user, "update_trip", args)
    assert {:ok, replay} = call(user, "update_trip", args)
    assert Jason.decode!(Jason.encode!(result)) == replay
    assert hd(Planning.get_trip!(first.trip_id).notes).text == "<p>Start</p><p>plus</p>"
  end

  test "deleting a parent with a linked expense requires confirmation and preserves siblings", %{
    user: user
  } do
    {:ok, first} =
      create(user, [
        item("activity", %{"name" => "Paid", "day_index" => 0, "cost" => cost("10", "USD")}),
        item("activity", %{"name" => "Free", "day_index" => 0}),
        item("note", %{"title" => "Sibling", "text" => "Keep"})
      ])

    [paid, free, note] = first.results
    expense_id = Planning.get_activity!(paid.id).expense.id

    without =
      edit(first, %{
        "items" => [
          %{"type" => "activity", "id" => free.id},
          %{"type" => "activity", "id" => paid.id}
        ]
      })

    assert {:error, %{code: "linked_cost_confirmation_required"}} =
             call(user, "delete_trip_items", without)

    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision

    assert {:ok, updated} =
             call(
               user,
               "delete_trip_items",
               edit(first, %{
                 "items" => [%{"type" => "activity", "id" => paid.id, "delete_cost" => true}]
               })
             )

    trip = Planning.get_trip!(first.trip_id)
    refute Enum.any?(trip.activities, &(&1.id == paid.id))
    refute Enum.any?(trip.expenses, &(&1.id == expense_id))
    assert Enum.any?(trip.activities, &(&1.id == free.id))
    assert Enum.any?(trip.notes, &(&1.id == note.id))

    assert {:ok, _} =
             call(
               user,
               "delete_trip_items",
               edit(updated, %{"items" => [%{"type" => "activity", "id" => free.id}]})
             )
  end

  test "food setting changes invalidate the expected revision", %{user: user} do
    {:ok, first} = create(user, [])
    trip = Planning.get_trip!(first.trip_id)
    food = Planning.get_food_budget_category!(trip)

    assert {:ok, _} =
             Planning.update_budget_category(food, %{
               "food_setting" => %{"calculation_mode" => "total"}
             })

    assert {:error, %{code: "revision_conflict"}} =
             call(user, "update_trip", edit(first, %{"trip" => %{"name" => "Stale"}}))

    assert Planning.get_trip!(first.trip_id).name == trip.name
  end

  test "finishing a dated trip requires consent before replacing category estimates", %{
    user: user
  } do
    {:ok, first} = create(user, [])

    {:ok, dated} =
      call(
        user,
        "update_trip",
        edit(first, %{
          "trip" => %{
            "status" => "planned",
            "start_date" => "2027-05-01",
            "end_date" => "2027-05-03"
          }
        })
      )

    trip = Planning.get_trip!(dated.trip_id)

    {:ok, category} =
      Planning.create_budget_category(trip, %{
        name: "Fuel",
        estimated_expense: %{price: Money.new(:EUR, 5000)}
      })

    {:ok, actual} =
      Planning.create_budget_category_actual_expense(category, %{
        name: "Fuel receipt",
        price: Money.new(:EUR, 3000)
      })

    before = Planning.get_trip!(trip.id)
    revision = Records.revision(before)
    args = edit(%{trip_id: trip.id, revision: revision}, %{"trip" => %{"status" => "finished"}})
    assert {:error, %{code: "budget_recalculation_required"}} = call(user, "update_trip", args)
    after_rejection = Planning.get_trip!(trip.id)
    assert after_rejection.status == before.status
    assert Records.revision(after_rejection) == revision

    assert Money.equal?(
             Planning.get_budget_category!(category.id).estimated_expense.price,
             Money.new(:EUR, 5000)
           )

    assert Money.equal?(Planning.get_expense!(actual.id).price, Money.new(:EUR, 3000))

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               args |> Map.put("request_id", request()) |> Map.put("recalculate_budget", true)
             )

    assert Planning.get_trip!(trip.id).status == "2_finished"

    assert Money.equal?(
             Planning.get_budget_category!(category.id).estimated_expense.price,
             Money.new(:EUR, 3000)
           )

    assert Money.equal?(Planning.get_expense!(actual.id).price, Money.new(:EUR, 3000))
  end

  test "a text edit cannot turn an existing href into a dangerous URL", %{user: user} do
    {:ok, first} =
      create(user, [
        item("note", %{"title" => "Link", "text" => ~s(<a href="https://example.com">Link</a>)})
      ])

    id = hd(first.results).id

    before = Planning.get_note!(id).text

    assert {:error, %{code: "invalid_arguments"}} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "items" => [
                   text_patch("note", id, [text_edit("text", "https:", "javascript:")])
                 ]
               })
             )

    assert Planning.get_note!(id).text == before
    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
  end

  test "unchanged raw text and appends preserve existing HTML attributes exactly", %{user: user} do
    {:ok, first} = create(user, [item("note", %{"title" => "Link"})])
    id = hd(first.results).id

    original =
      ~s(<p>Read <a href="https://example.com" target="_blank" rel="noopener">this</a></p>)

    {:ok, _} = Planning.update_note(Planning.get_note!(id), %{text: original})
    trip = Planning.get_trip!(first.trip_id)
    current = %{trip_id: trip.id, revision: Records.revision(trip)}

    assert {:ok, unchanged} =
             call(
               user,
               "update_trip",
               edit(current, %{"items" => [patch("note", id, %{"text" => original})]})
             )

    assert Planning.get_note!(id).text == original

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               edit(unchanged, %{
                 "items" => [text_patch("note", id, [text_edit("text", "", " More")])]
               })
             )

    assert Planning.get_note!(id).text == original <> "<p>More</p>"
  end

  test "accumulated appends exceeding the prose limit roll back atomically", %{user: user} do
    body = String.duplicate("a", 7_995)
    {:ok, first} = create(user, [item("note", %{"title" => "Long", "text" => body})])
    id = hd(first.results).id

    args =
      edit(first, %{
        "trip" => %{"name" => "Changed"},
        "items" => [
          text_patch("note", id, [text_edit("text", "", "123"), text_edit("text", "", "456")])
        ]
      })

    assert {:error, %{code: "invalid_arguments"}} = call(user, "update_trip", args)
    assert Planning.get_note!(id).text == Markdown.to_html(body)
    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
  end

  test "replacing visible text preserves unrelated HTML attributes byte for byte", %{user: user} do
    {:ok, first} = create(user, [item("note", %{"title" => "Guide"})])
    id = hd(first.results).id

    original =
      ~s(<p style="color:red">Read <a href="https://example.com" target="_blank" rel="noopener">this</a> old text</p>)

    {:ok, _} = Planning.update_note(Planning.get_note!(id), %{text: original})
    trip = Planning.get_trip!(first.trip_id)
    current = %{trip_id: trip.id, revision: Records.revision(trip)}

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               edit(current, %{
                 "items" => [text_patch("note", id, [text_edit("text", "old text", "new text")])]
               })
             )

    assert Planning.get_note!(id).text == String.replace(original, "old text", "new text")
  end

  test "overlapping text matches reject and roll back earlier edits", %{user: user} do
    {:ok, first} =
      create(user, [
        item("note", %{"title" => "First", "text" => "unique original"}),
        item("note", %{"title" => "Second", "text" => "aaa"})
      ])

    [one, two] = first.results

    args =
      edit(first, %{
        "trip" => %{"name" => "Changed"},
        "items" => [
          text_patch("note", one.id, [text_edit("text", "unique", "changed")]),
          text_patch("note", two.id, [text_edit("text", "aa", "x")])
        ]
      })

    assert {:error, %{code: "text_edit_conflict"}} = call(user, "update_trip", args)
    assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    assert Planning.get_note!(one.id).text == "<p>unique original</p>"
    assert Planning.get_note!(two.id).text == "<p>aaa</p>"
  end

  test "foreign items and protected expenses cannot be deleted and prior deletions roll back", %{
    user: user
  } do
    {:ok, first} =
      create(user, [
        item("note", %{"title" => "Keep", "text" => "Original"}),
        item("activity", %{"name" => "Paid", "day_index" => 0, "cost" => cost("12", "USD")})
      ])

    {:ok, other} = create(user, [item("note", %{"title" => "Foreign", "text" => "Other trip"})])
    [note, activity] = first.results
    foreign = hd(other.results)
    trip = Planning.get_trip!(first.trip_id)
    linked_id = Planning.get_activity!(activity.id).expense.id
    category = Planning.get_food_budget_category!(trip)
    estimate_id = category.estimated_expense.id

    for forbidden <- [
          %{"type" => "note", "id" => foreign.id},
          %{"type" => "expense", "id" => linked_id},
          %{"type" => "expense", "id" => estimate_id}
        ] do
      args = edit(first, %{"items" => [%{"type" => "note", "id" => note.id}, forbidden]})
      assert {:error, _} = call(user, "delete_trip_items", args)
      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
      assert Planning.get_note!(note.id).text == "<p>Original</p>"
      assert Planning.get_note!(foreign.id).text == "<p>Other trip</p>"
      assert Money.equal?(Planning.get_expense!(linked_id).price, Money.new(:USD, "12"))
      assert Planning.get_expense!(estimate_id).id == estimate_id
    end
  end

  test "all linked itinerary expense types require deletion confirmation", %{user: user} do
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")

    {:ok, first} =
      create(user, [
        item("accommodation", %{
          "name" => "Hotel",
          "start_day" => 0,
          "end_day" => 2,
          "cost" => cost("10", "USD")
        }),
        item("transfer", %{
          "transport_mode" => "train",
          "departure_city_id" => berlin.id,
          "arrival_city_id" => hamburg.id,
          "departure_time" => "08:00",
          "arrival_time" => "10:00",
          "day_index" => 0,
          "cost" => cost("20", "USD")
        }),
        item("day_expense", %{"name" => "Transit", "day_index" => 0, "cost" => cost("5", "USD")})
      ])

    for result <- first.results do
      args = edit(first, %{"items" => [%{"type" => result.type, "id" => result.id}]})

      assert {:error, %{code: "linked_cost_confirmation_required"}} =
               call(user, "delete_trip_items", args)

      assert Records.revision(Planning.get_trip!(first.trip_id)) == first.revision
    end

    assert {:ok, _} =
             call(
               user,
               "delete_trip_items",
               edit(first, %{
                 "items" =>
                   Enum.map(
                     first.results,
                     &%{"type" => &1.type, "id" => &1.id, "delete_cost" => true}
                   )
               })
             )

    trip = Planning.get_trip!(first.trip_id)
    assert trip.accommodations == []
    assert trip.transfers == []
    assert trip.day_expenses == []
  end

  test "explicitly adjusted ranges allow shortening and preserve linked costs", %{user: user} do
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

    {:ok, first} =
      create(user, [
        item("destination", %{"city_id" => berlin.id, "start_day" => 0, "end_day" => 2}),
        item("accommodation", %{
          "name" => "Hotel",
          "start_day" => 0,
          "end_day" => 2,
          "cost" => cost("30", "USD")
        })
      ])

    [destination, stay] = first.results
    before = hd(Planning.get_trip!(first.trip_id).accommodations).expense

    assert {:ok, adjusted} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "items" => [
                   patch("destination", destination.id, %{"end_day" => 1}),
                   patch("accommodation", stay.id, %{"end_day" => 1})
                 ]
               })
             )

    assert {:ok, _} = call(user, "update_trip", edit(adjusted, %{"trip" => %{"duration" => 2}}))
    trip = Planning.get_trip!(first.trip_id)
    assert trip.duration == 2
    assert {hd(trip.destinations).start_day, hd(trip.destinations).end_day} == {0, 1}
    saved = hd(trip.accommodations)
    assert {saved.start_day, saved.end_day} == {0, 0}
    assert saved.expense.id == before.id
    assert Money.equal?(saved.expense.price, before.price)
  end
end
