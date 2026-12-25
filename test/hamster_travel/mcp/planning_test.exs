defmodule HamsterTravel.Mcp.PlanningTest do
  use HamsterTravel.DataCase

  import HamsterTravel.AccountsFixtures
  import HamsterTravel.GeoFixtures
  import HamsterTravel.PlanningFixtures

  alias HamsterTravel.Mcp
  alias HamsterTravel.Mcp.{Catalog, Records}
  alias HamsterTravel.Planning

  @scopes ~w(travel:read travel:write)

  setup do
    %{user: user_fixture()}
  end

  defp call(user, name, args), do: Mcp.call(user, @scopes, name, args)
  defp request, do: Ecto.UUID.generate()

  defp activity(name, day \\ 0),
    do: %{"type" => "activity", "ref" => name, "data" => %{"name" => name, "day_index" => day}}

  defp create(user, extra) do
    call(
      user,
      "create_trip",
      Map.merge(
        %{"request_id" => request(), "trip" => %{"name" => "Family weekend", "duration" => 3}},
        extra
      )
    )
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

  test "creates a full public draft with ordered activities and notes in one call", %{user: user} do
    geonames_fixture()
    city = HamsterTravel.Geo.find_city_by_geonames_id("2950159")

    {:ok, result} =
      create(user, %{
        "items" => [
          %{
            "type" => "destination",
            "data" => %{"city_id" => city.id, "start_day" => 0, "end_day" => 2}
          },
          activity("Museum"),
          activity("Park"),
          %{"type" => "note", "data" => %{"title" => "Cuisine", "text" => "<p>Local dishes</p>"}}
        ]
      })

    trip = Planning.get_trip!(result.trip_id)
    refute trip.private
    assert trip.status == "0_draft"
    assert trip.author_id == user.id
    assert Enum.map(trip.activities, & &1.name) == ["Museum", "Park"]
    assert hd(trip.destinations).city_id == city.id
    assert hd(trip.notes).title == "Cuisine"
    assert length(result.results) == 4
  end

  test "trip flags are absent from MCP inputs and summaries", %{user: user} do
    for flag <- ~w(private dates_unknown) do
      for tool <- ~w(create_trip update_trip) do
        args =
          if tool == "create_trip" do
            %{"request_id" => request(), "trip" => %{"name" => "Flags", flag => true}}
          else
            %{
              "request_id" => request(),
              "trip_id" => Ecto.UUID.generate(),
              "expected_revision" => "revision",
              "trip" => %{flag => true}
            }
          end

        assert {:error, %{code: "invalid_arguments", path: "arguments.trip"}} =
                 call(user, tool, args)
      end
    end

    {:ok, created} = create(user, %{})
    {:ok, read} = call(user, "get_trip", %{"trip_id" => created.trip_id, "sections" => []})
    {:ok, %{trips: summaries}} = call(user, "search_trips", %{})

    for summary <- [read.trip | summaries] do
      refute Map.has_key?(summary, :private)
      refute Map.has_key?(summary, :dates_unknown)
    end
  end

  test "a complete date range derives duration when creating a public trip", %{user: user} do
    assert {:ok, created} =
             create(user, %{
               "trip" => %{
                 "name" => "Dated trip",
                 "start_date" => "2027-05-01",
                 "end_date" => "2027-05-03"
               }
             })

    trip = Planning.get_trip!(created.trip_id)
    assert {trip.start_date, trip.end_date, trip.duration} == {~D[2027-05-01], ~D[2027-05-03], 3}
    refute trip.private
    refute trip.dates_unknown
  end

  test "duration switches a dated trip to duration-only planning", %{user: user} do
    {:ok, created} =
      create(user, %{
        "trip" => %{
          "name" => "Dated trip",
          "start_date" => "2027-05-01",
          "end_date" => "2027-05-03"
        },
        "items" => [activity("Last day", 2)]
      })

    assert {:ok, updated} =
             call(user, "update_trip", edit(created, %{"trip" => %{"duration" => 4}}))

    trip = Planning.get_trip!(updated.trip_id)
    assert trip.dates_unknown
    assert trip.duration == 4
    assert is_nil(trip.start_date)
    assert is_nil(trip.end_date)
    assert hd(trip.activities).day_index == 2
  end

  test "finished trips require dates through the public scheduling fields", %{user: user} do
    assert {:error, %{code: "validation_error", fields: fields}} =
             create(user, %{
               "trip" => %{"name" => "Finished", "status" => "finished", "duration" => 3}
             })

    assert fields.start_date == ["dates must be known for a finished trip"]
    refute Map.has_key?(fields, :dates_unknown)
  end

  test "metadata-only patches preserve dates and existing private visibility", %{user: user} do
    trip =
      trip_fixture(user, %{
        private: true,
        dates_unknown: false,
        start_date: ~D[2027-05-01],
        end_date: ~D[2027-05-03]
      })
      |> then(&Planning.get_trip!(&1.id))

    assert {:ok, updated} =
             call(
               user,
               "update_trip",
               edit(%{trip_id: trip.id, revision: Records.revision(trip)}, %{
                 "trip" => %{"name" => "Renamed"}
               })
             )

    saved = Planning.get_trip!(updated.trip_id)
    assert saved.private

    assert {saved.start_date, saved.end_date, saved.duration} ==
             {trip.start_date, trip.end_date, trip.duration}

    refute saved.dates_unknown
    refute Records.revision(saved) == Records.revision(%{saved | private: false})
  end

  test "partial and conflicting schedules fail atomically", %{user: user} do
    invalid_schedules = [
      %{"start_date" => "2027-05-01"},
      %{"end_date" => "2027-05-03"},
      %{"start_date" => "2027-05-01", "duration" => 3},
      %{"start_date" => "2027-05-01", "end_date" => "2027-05-03", "duration" => 3}
    ]

    {:ok, created} = create(user, %{})

    for schedule <- invalid_schedules do
      assert {:error, %{code: "invalid_arguments"}} =
               create(user, %{"trip" => Map.put(schedule, "name", "Invalid")})

      assert {:error, %{code: "invalid_arguments"}} =
               call(
                 user,
                 "update_trip",
                 edit(created, %{
                   "trip" => schedule,
                   "items" => [activity("Should roll back")]
                 })
               )
    end

    trip = Planning.get_trip!(created.trip_id)
    assert trip.activities == []
    assert Records.revision(trip) == created.revision
  end

  test "selective paginated reads omit prose until full detail is requested", %{user: user} do
    {:ok, result} =
      create(user, %{
        "items" => [
          activity("First"),
          activity("Second", 1),
          %{"type" => "note", "data" => %{"title" => "Food", "text" => "Long food guide"}}
        ]
      })

    {:ok, read} =
      call(user, "get_trip", %{
        "trip_id" => result.trip_id,
        "sections" => ["activities", "notes"],
        "days" => [0],
        "limit" => 1
      })

    assert [%{name: "First"}] = read.activities.items
    refute Map.has_key?(hd(read.notes.items), :text)
    refute Map.has_key?(read, :destinations)
    assert read.revision == result.revision

    {:ok, full} =
      call(user, "get_trip", %{
        "trip_id" => result.trip_id,
        "sections" => ["notes"],
        "detail" => "full"
      })

    assert hd(full.notes.items).text == "Long food guide"
  end

  test "retries return the original receipt and changed arguments conflict", %{user: user} do
    args = %{"request_id" => request(), "trip" => %{"name" => "One trip"}}
    {:ok, first} = call(user, "create_trip", args)
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{first.trip_id}")
    {:ok, retry} = call(user, "create_trip", args)
    assert Jason.encode!(first) |> Jason.decode!() == retry

    assert {:error, %{code: "idempotency_conflict"}} =
             call(user, "create_trip", Map.put(args, "trip", %{"name" => "Another trip"}))

    refute_received {_, _}
  end

  test "successful batch emits only one trip update with the complete saved state", %{user: user} do
    trip = trip_fixture(user, %{}) |> then(&Planning.get_trip!(&1.id))
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")

    args =
      edit(%{trip_id: trip.id, revision: Records.revision(trip)}, %{
        "trip" => %{"name" => "Updated family trip"},
        "items" => [
          activity("Museum"),
          activity("Park", 1),
          %{"type" => "note", "data" => %{"title" => "Food", "text" => "Local dishes"}}
        ],
        "move_day" => %{"from" => 0, "to" => 2}
      })

    assert {:ok, result} = call(user, "update_trip", args)
    assert_receive {[:trip, :updated], %{value: updated_trip}}
    assert updated_trip.id == trip.id
    assert updated_trip.name == "Updated family trip"
    assert Enum.find(updated_trip.activities, &(&1.name == "Museum")).day_index == 2
    assert Enum.find(updated_trip.activities, &(&1.name == "Park")).day_index == 0
    assert hd(updated_trip.notes).text == "<p>Local dishes</p>"
    assert Records.revision(updated_trip) == result.revision
    assert Records.revision(Planning.get_trip!(trip.id)) == result.revision
    refute_received {_, _}
  end

  test "batch failure rolls everything back and emits no notifications", %{user: user} do
    trip = trip_fixture(user, %{}) |> then(&Planning.get_trip!(&1.id))
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")

    args =
      edit(
        %{trip_id: trip.id, revision: Records.revision(trip)},
        %{"items" => [activity("Valid"), activity("Outside", 8)]}
      )

    assert {:error, %{code: "invalid_arguments"}} = call(user, "update_trip", args)
    assert Planning.list_activities(trip) == []
    refute_received {_, _}
  end

  test "dry run validates but persists no trip or receipt", %{user: user} do
    id = request()

    args = %{
      "request_id" => id,
      "trip" => %{"name" => "Preview"},
      "dry_run" => true,
      "items" => [activity("Preview stop")]
    }

    assert {:ok, %{dry_run: true, trip_id: temporary}} = call(user, "create_trip", args)
    refute Planning.get_trip(temporary)
    assert {:ok, _} = call(user, "create_trip", Map.delete(args, "dry_run"))
  end

  test "dry run on an existing trip emits no notifications or changes", %{user: user} do
    trip = trip_fixture(user, %{}) |> then(&Planning.get_trip!(&1.id))
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip.id}")
    revision = Records.revision(trip)

    args =
      edit(%{trip_id: trip.id, revision: revision}, %{
        "dry_run" => true,
        "trip" => %{"name" => "Preview"},
        "items" => [activity("Preview stop")],
        "move_day" => %{"from" => 0, "to" => 2}
      })

    assert {:ok, %{dry_run: true}} = call(user, "update_trip", args)
    assert Records.revision(Planning.get_trip!(trip.id)) == revision
    refute_received {_, _}
  end

  test "updates reorder and move activities and stale revisions fail", %{user: user} do
    {:ok, first} = create(user, %{"items" => [activity("Museum"), activity("Park")]})
    [museum, park] = first.results

    {:ok, updated} =
      call(
        user,
        "update_trip",
        edit(first, %{
          "items" => [
            %{"type" => "activity", "id" => park.id, "data" => %{"position" => 0}},
            %{"type" => "activity", "id" => museum.id, "data" => %{"day_index" => 1}}
          ]
        })
      )

    trip = Planning.get_trip!(first.trip_id)
    activities = Planning.list_activities(trip)
    assert Enum.map(activities, & &1.id) == [park.id, museum.id]
    assert List.last(activities).day_index == 1
    assert updated.revision != first.revision

    assert {:error, %{code: "revision_conflict"}} =
             call(user, "update_trip", edit(first, %{"items" => []}))
  end

  test "whole-day moves and deletes use the same revision contract", %{user: user} do
    {:ok, first} = create(user, %{"items" => [activity("Day zero"), activity("Day one", 1)]})

    {:ok, moved} =
      call(user, "update_trip", edit(first, %{"move_day" => %{"from" => 0, "to" => 2}}))

    trip = Planning.get_trip!(first.trip_id)
    assert Enum.find(trip.activities, &(&1.name == "Day zero")).day_index == 2
    item = hd(first.results)

    assert {:ok, _} =
             call(
               user,
               "delete_trip_items",
               edit(
                 moved,
                 %{"items" => [%{"type" => "activity", "id" => item.id}]}
               )
             )

    assert length(Planning.list_activities(trip)) == 1
  end

  test "public readers cannot edit and foreign private trips stay hidden", %{user: user} do
    owner = user_fixture()
    public = trip_fixture(owner, %{}) |> then(&Planning.get_trip!(&1.id))
    private = trip_fixture(owner, %{private: true})
    assert {:ok, %{editable: false}} = call(user, "get_trip", %{"trip_id" => public.id})

    assert {:error, %{code: "forbidden"}} =
             call(
               user,
               "update_trip",
               edit(%{trip_id: public.id, revision: Records.revision(public)}, %{
                 "trip" => %{"name" => "Changed"}
               })
             )

    assert {:error, %{code: "not_found"}} = call(user, "get_trip", %{"trip_id" => private.id})
    assert {:ok, %{trips: trips}} = call(user, "search_trips", %{})
    refute Enum.any?(trips, &(&1.id == private.id))
  end

  test "participant can edit, but item IDs cannot escape the authorized trip", %{user: user} do
    owner = user_fixture()
    trip = trip_fixture(owner, %{private: true})
    {:ok, _} = HamsterTravel.Social.add_friends(owner.id, user.id)
    {:ok, _} = Planning.add_trip_participant(trip, owner, user.id)
    trip = Planning.get_trip!(trip.id)
    foreign = activity_fixture()
    first = %{trip_id: trip.id, revision: Records.revision(trip)}
    assert {:ok, _} = call(user, "update_trip", edit(first, %{"items" => [activity("Allowed")]}))
    trip = Planning.get_trip!(trip.id)

    assert {:error, %{code: "not_found"}} =
             call(
               user,
               "update_trip",
               edit(%{trip_id: trip.id, revision: Records.revision(trip)}, %{
                 "items" => [
                   %{"type" => "activity", "id" => foreign.id, "data" => %{"name" => "Stolen"}}
                 ]
               })
             )

    assert Planning.get_activity!(foreign.id).name == foreign.name
  end

  test "updating linked costs preserves the expense and rejects persistence fields", %{user: user} do
    {:ok, first} =
      create(user, %{
        "items" => [
          Map.put(activity("Museum"), "data", %{
            "name" => "Museum",
            "day_index" => 0,
            "cost" => %{"amount" => "12.50"}
          })
        ]
      })

    item = hd(first.results)
    before = Planning.get_activity!(item.id)

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "items" => [
                   %{
                     "type" => "activity",
                     "id" => item.id,
                     "data" => %{"cost" => %{"amount" => "15.00"}}
                   }
                 ]
               })
             )

    after_edit = Planning.get_activity!(item.id)
    assert after_edit.expense.id == before.expense.id
    assert Money.equal?(after_edit.expense.price, Money.new(:EUR, "15.00"))

    assert {:error, %{code: "invalid_arguments"}} =
             create(
               user,
               %{"items" => [%{"type" => "activity", "data" => %{"trip_id" => first.trip_id}}]}
             )
  end

  test "invalid money, unknown cities, links and out of range days fail atomically", %{user: user} do
    for data <- [
          %{"cost" => %{"amount" => "nonsense"}},
          %{"cost" => %{"amount" => "NaN"}},
          %{"cost" => %{"amount" => "1e999999999"}},
          %{"cost" => %{"amount" => "-1"}},
          %{"cost" => %{"amount" => "1", "currency" => "XYZ"}},
          %{"link" => "javascript:alert(1)"},
          %{"day_index" => 29}
        ] do
      item = %{
        "type" => "activity",
        "data" => Map.merge(%{"name" => "Bad", "day_index" => 0}, data)
      }

      assert {:error, _} = create(user, %{"items" => [item]})
    end

    assert {:error, _} =
             create(user, %{
               "items" => [
                 %{
                   "type" => "destination",
                   "data" => %{"city_id" => 2_000_000_000, "start_day" => 0, "end_day" => 0}
                 }
               ]
             })
  end

  test "sanitizes generated HTML and enforces scopes and bounded schemas", %{user: user} do
    {:ok, first} =
      create(user, %{
        "items" => [
          %{
            "type" => "note",
            "data" => %{
              "title" => "Food",
              "text" => "<p>Good</p><script>alert(1)</script><img src=x onerror=alert(1)>"
            }
          }
        ]
      })

    trip = Planning.get_trip!(first.trip_id)
    refute hd(trip.notes).text =~ "<script"
    refute hd(trip.notes).text =~ "onerror"

    assert {:error, %{code: "insufficient_scope"}} =
             Mcp.call(user, ["travel:read"], "create_trip", %{})

    assert {:error, %{code: "invalid_arguments"}} =
             create(user, %{"items" => List.duplicate(activity("Many"), 101)})

    assert {:error, %{code: "not_found"}} = call(user, "get_trip", %{"trip_id" => "invalid"})
    assert Enum.all?(Catalog.tools(), &(&1["inputSchema"]["additionalProperties"] == false))
  end

  test "search and read pagination expose continuation without returning every item", %{
    user: user
  } do
    trip_fixture(user, %{name: "Family one"})
    trip_fixture(user, %{name: "Family two"})

    assert {:ok, %{trips: [_], next_offset: 1}} =
             call(user, "search_trips", %{"query" => "Family", "limit" => 1})

    {:ok, result} = create(user, %{"items" => [activity("A"), activity("B")]})

    {:ok, read} =
      call(user, "get_trip", %{
        "trip_id" => result.trip_id,
        "sections" => ["activities"],
        "limit" => 1
      })

    assert read.activities.next_offset == 1

    {:ok, next} =
      call(user, "get_trip", %{
        "trip_id" => result.trip_id,
        "sections" => ["activities"],
        "limit" => 1,
        "offset" => 1
      })

    assert hd(next.activities.items).name == "B"
  end

  test "all itinerary record types can be created, updated, read, and deleted", %{user: user} do
    geonames_fixture()
    berlin = HamsterTravel.Geo.find_city_by_geonames_id("2950159")
    hamburg = HamsterTravel.Geo.find_city_by_geonames_id("2911298")
    cost = %{"amount" => "25.50", "currency" => "EUR"}

    {:ok, first} =
      create(user, %{
        "items" => [
          %{
            "type" => "destination",
            "data" => %{"city_id" => berlin.id, "start_day" => 0, "end_day" => 2}
          },
          %{
            "type" => "accommodation",
            "data" => %{"name" => "Hotel", "start_day" => 0, "end_day" => 1, "cost" => cost}
          },
          %{
            "type" => "transfer",
            "data" => %{
              "transport_mode" => "train",
              "departure_city_id" => berlin.id,
              "arrival_city_id" => hamburg.id,
              "day_index" => 1,
              "departure_time" => "08:00",
              "arrival_time" => "10:00",
              "cost" => cost
            }
          },
          %{
            "type" => "day_expense",
            "data" => %{"name" => "Metro", "day_index" => 0, "cost" => cost}
          },
          %{"type" => "expense", "data" => %{"name" => "Insurance", "cost" => cost}}
        ]
      })

    {:ok, read} =
      call(user, "get_trip", %{
        "trip_id" => first.trip_id,
        "sections" => Catalog.sections(),
        "detail" => "full"
      })

    assert hd(read.transfers.items).cost.amount == "25.50"
    assert hd(read.accommodations.items).name == "Hotel"

    patches =
      Enum.map(first.results, fn item ->
        data =
          case item.type do
            "destination" -> %{"end_day" => 1}
            "transfer" -> %{"note" => "Platform 2", "cost" => %{"amount" => "30.00"}}
            _ -> %{"name" => "Updated", "cost" => %{"amount" => "30.00"}}
          end

        %{"type" => item.type, "id" => item.id, "data" => data}
      end)

    {:ok, updated} = call(user, "update_trip", edit(first, %{"items" => patches}))

    deletions =
      Enum.map(first.results, &%{"type" => &1.type, "id" => &1.id, "delete_cost" => true})

    assert {:ok, _} = call(user, "delete_trip_items", edit(updated, %{"items" => deletions}))
    trip = Planning.get_trip!(first.trip_id)

    for section <- [:destinations, :accommodations, :transfers, :day_expenses],
        do: assert(Map.fetch!(trip, section) == [])
  end

  test "city lookups resolve multiple names in one call", %{user: user} do
    geonames_fixture()

    assert {:ok, %{results: [berlin, hamburg]}} =
             call(user, "search_cities", %{"queries" => ["Berlin", "Hamburg"]})

    assert hd(berlin.cities).name == "Berlin"
    assert hd(hamburg.cities).country == "DE"
  end

  test "city lookups return the trimmed city prefix used for each query", %{user: user} do
    geonames_fixture()

    assert {:ok, %{results: [berlin, hamburg, russian, empty]}} =
             call(user, "search_cities", %{
               "queries" => [
                 "  Berlin, Germany  ",
                 "Hamburg, DE, Europe",
                 "Берлин, Германия",
                 ", Austria"
               ]
             })

    assert berlin.query == "Berlin"
    assert hd(berlin.cities).name == "Berlin"
    assert hamburg.query == "Hamburg"
    assert hd(hamburg.cities).name == "Hamburg"
    assert russian.query == "Берлин"
    assert hd(russian.cities).name == "Berlin"
    assert empty == %{query: "", cities: []}
  end

  test "metadata date changes derive duration and invalid shortening rolls back", %{user: user} do
    {:ok, first} = create(user, %{"items" => [activity("Last day", 2)]})

    assert {:error, %{code: "invalid_arguments"}} =
             call(user, "update_trip", edit(first, %{"trip" => %{"duration" => 1}}))

    assert Planning.get_trip!(first.trip_id).duration == 3

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "trip" => %{
                   "start_date" => "2027-05-01",
                   "end_date" => "2027-05-03",
                   "name" => "Dated trip",
                   "status" => "planned"
                 }
               })
             )

    trip = Planning.get_trip!(first.trip_id)
    refute trip.dates_unknown
    assert trip.duration == 3
    assert trip.status == "1_planned"
  end

  test "read pagination follows activity positions independent of database row order", %{
    user: user
  } do
    {:ok, first} =
      create(user, %{"items" => [activity("First"), activity("Second"), activity("Third")]})

    third = List.last(first.results)

    assert {:ok, _} =
             call(
               user,
               "update_trip",
               edit(first, %{
                 "items" => [
                   %{"type" => "activity", "id" => third.id, "data" => %{"position" => 0}}
                 ]
               })
             )

    {:ok, read} =
      call(user, "get_trip", %{
        "trip_id" => first.trip_id,
        "sections" => ["activities"],
        "limit" => 1
      })

    assert hd(read.activities.items).name == "Third"
  end
end
