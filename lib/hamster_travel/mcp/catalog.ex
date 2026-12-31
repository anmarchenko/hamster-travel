defmodule HamsterTravel.Mcp.Catalog do
  @moduledoc "MCP tool definitions. Schemas are also enforced before executing any tool."
  alias HamsterTravel.Mcp.JournalSchema
  alias HamsterTravel.Mcp.Schema, as: S

  @types ~w(destination accommodation transfer activity bookmarked_place note day_expense expense)
  @sections ~w(destinations accommodations transfers activities bookmarked_places notes day_expenses expenses photos)
  @place_purposes ~w(activity accommodation airport train_station bus_station ferry_terminal transfer address)

  @spec types() :: [String.t()]
  def types, do: @types

  @spec sections() :: [String.t()]
  def sections, do: @sections

  @spec tools() :: [map()]
  def tools do
    [
      tool(
        "search_trips",
        "Find accessible trips by name or destination; returns compact summaries, never itineraries.",
        S.object(
          %{
            "query" => S.string(200),
            "status" => S.enum(~w(all draft planned finished)),
            "limit" => S.integer(1, 50),
            "offset" => S.integer()
          },
          []
        ),
        :read
      ),
      tool(
        "get_trip",
        "Read a trip/revision; full prose is Markdown; bookmark descriptions are plain text. Select sections/days to reduce tokens; notes and bookmarks are trip-wide.",
        S.object(
          %{
            "trip_id" => S.string(36),
            "sections" => S.array(S.enum(@sections), 9),
            "days" => S.array(S.integer(0, 29), 30),
            "detail" => S.enum(~w(summary full)),
            "offset" => S.integer(),
            "limit" => S.integer(1, 100)
          },
          ["trip_id"]
        ),
        :read
      ),
      tool(
        "search_cities",
        "Resolve up to 20 city names in one call. Text after the first comma is removed; response query shows the city query used. Use returned IDs for destinations and transfers.",
        S.object(%{"queries" => S.array(S.string(100), 20, 1)}, ["queries"]),
        :read
      ),
      tool(
        "search_places",
        "Find locations for activities, bookmarked places, hotels and transfer endpoints. Returns names, addresses and coordinates to copy into item locations.",
        S.object(
          %{
            "queries" =>
              S.array(
                S.object(
                  %{
                    "query" => S.string(256),
                    "purpose" => S.enum(@place_purposes),
                    "city_id" => S.integer(1)
                  },
                  ["query", "purpose"]
                ),
                5,
                1
              ),
            "language" => S.enum(~w(en ru))
          },
          ["queries"]
        ),
        :read
      ),
      tool(
        "create_trip",
        "Create a public trip and up to 100 items atomically. Supply dates or duration. Prose is Markdown; bookmark descriptions are plain text. Use request_id for retries.",
        S.object(
          Map.merge(write_fields(), %{
            "trip" => trip_schema(),
            "items" => S.array(item_schema(false))
          }),
          ["request_id", "trip"]
        ),
        :write
      ),
      tool(
        "update_trip",
        "Atomically patch metadata/items; omitted fields survive. Prose and text_edits use Markdown; bookmark descriptions and their text_edits use plain text. Requires revision.",
        S.object(
          Map.merge(edit_fields(), %{
            "trip" => trip_schema(),
            "items" => S.array(item_schema(true)),
            "recalculate_budget" => %{"type" => "boolean"},
            "move_day" =>
              S.object(%{"from" => S.integer(0, 29), "to" => S.integer(0, 29)}, ["from", "to"])
          }),
          ["request_id", "trip_id", "expected_revision"]
        ),
        :update
      ),
      photo_upload_tool(),
      tool(
        "get_journal_skill",
        "Read the Hamster Travel skill for creating and editing illustrated journals.",
        S.object(%{}),
        :read
      ),
      tool(
        "get_journal",
        "Read a finished trip's shared journal, illustrations and revision. Private entries are opt-in.",
        S.object(%{"trip_id" => S.string(36), "include_memories" => %{"type" => "boolean"}}, [
          "trip_id"
        ]),
        :read
      ),
      tool(
        "save_journal",
        "Create or edit a journal. Upsert complete days and discoveries by key. Omitted records survive. Read get_journal_skill first.",
        S.object(
          Map.put(edit_fields(), "changes", JournalSchema.changes()),
          ~w(request_id trip_id expected_revision changes)
        ),
        :update
      ),
      illustration_tool(),
      tool(
        "delete_trip_items",
        "Delete explicitly requested items atomically. Linked expenses require delete_cost=true. Never infer removal from cleanup.",
        S.object(
          Map.merge(edit_fields(), %{
            "items" =>
              S.array(
                S.object(
                  %{
                    "type" => S.enum(@types),
                    "id" => S.integer(1),
                    "delete_cost" => %{"type" => "boolean"}
                  },
                  ["type", "id"]
                ),
                100,
                1
              )
          }),
          ["request_id", "trip_id", "expected_revision", "items"]
        ),
        :delete
      )
    ]
  end

  defp illustration_tool do
    tool(
      "upload_journal_illustration",
      "Add or replace one named journal watercolor or map in S3. Supply one file attachment or base64 image bytes, and the journal revision.",
      S.object(
        Map.merge(edit_fields(), %{
          "name" => S.string(60),
          "files" => S.array(JournalSchema.attachment(), 1, 1),
          "image_base64" => S.string(900_000)
        }),
        ~w(request_id trip_id expected_revision name)
      ),
      :update
    )
    |> Map.put("_meta", %{"openai/fileParams" => ["files"]})
  end

  defp photo_upload_tool do
    tool(
      "upload_trip_photos",
      "Upload 1–10 photo attachments to an existing activity, transfer or hotel. Each image can be up to 25 MB. Requires the latest revision; retries use request_id and stable file_id values.",
      S.object(
        Map.merge(edit_fields(), %{
          "entity_type" => S.enum(~w(activity transfer accommodation)),
          "entity_id" => S.integer(1),
          "photos" =>
            S.array(
              S.object(
                %{
                  "download_url" => S.string(8_000),
                  "file_id" => S.string(200),
                  "mime_type" => S.string(100),
                  "file_name" => S.string(255)
                },
                ~w(download_url file_id)
              ),
              10,
              1
            )
        }),
        ~w(request_id trip_id expected_revision entity_type entity_id photos)
      ),
      :write
    )
    |> Map.put("_meta", %{"openai/fileParams" => ["photos"]})
  end

  @spec data_fields(String.t()) :: map()
  def data_fields("destination"),
    do: %{
      "city_id" => S.integer(1),
      "start_day" => S.integer(0, 29),
      "end_day" => S.integer(0, 29)
    }

  def data_fields("accommodation") do
    Map.merge(place_fields(), %{
      "note" => S.string(),
      "start_day" => S.integer(0, 29) |> Map.put("description", "Zero-based check-in day."),
      "end_day" =>
        S.integer(1, 30)
        |> Map.put(
          "description",
          "Zero-based checkout day, exclusive. Friday check-in 0, Sunday checkout 2 means two nights."
        ),
      "cost" =>
        cost_schema() |> Map.put("description", "Total cost for the entire stay and party.")
    })
  end

  def data_fields("transfer") do
    Map.merge(
      named_strings(~w(vessel_number carrier departure_station arrival_station)),
      %{
        "transport_mode" => S.enum(~w(flight train bus car taxi boat)),
        "departure_city_id" => S.integer(1),
        "arrival_city_id" => S.integer(1),
        "day_index" => S.integer(0, 29),
        "departure_time" => transfer_time_schema("departure"),
        "arrival_time" => transfer_time_schema("arrival"),
        "note" => S.string(),
        "departure_location" => location_schema(false),
        "arrival_location" => location_schema(false),
        "cost" => cost_schema()
      }
    )
  end

  def data_fields("activity") do
    Map.merge(place_fields(), %{
      "description" => S.string(),
      "priority" => S.integer(1, 3),
      "day_index" => S.integer(0, 29),
      "position" => S.integer(0, 100),
      "cost" => cost_schema()
    })
  end

  def data_fields("bookmarked_place") do
    %{
      "name" => S.string(200),
      "address" => S.string(500),
      "location" => location_schema(true),
      "description" =>
        S.string()
        |> Map.put(
          "description",
          "Plain text: opening hours and a short useful comment or source URL."
        )
    }
  end

  def data_fields("note"),
    do: %{"title" => S.string(200), "text" => S.string(), "position" => S.integer(0, 100)}

  def data_fields("day_expense"),
    do:
      Map.merge(named_strings(~w(name link)), %{
        "day_index" => S.integer(0, 29),
        "position" => S.integer(0, 100),
        "cost" => cost_schema()
      })

  def data_fields("expense"), do: %{"name" => S.string(200), "cost" => cost_schema()}

  @spec trip_schema() :: map()
  def trip_schema do
    S.object(%{
      "name" => S.string(200),
      "status" => S.enum(~w(draft planned finished)),
      "duration" => S.integer(1, 30),
      "start_date" => S.string(10),
      "end_date" => S.string(10),
      "currency" => S.string(3),
      "people_count" => S.integer(1, 100)
    })
    |> Map.put(
      "description",
      "Supply start_date and end_date together, or duration. Omit scheduling fields to preserve an existing schedule."
    )
  end

  defp item_schema(update?) do
    %{
      "anyOf" =>
        Enum.map(@types, fn type ->
          fields = %{
            "type" => S.enum([type]),
            "ref" => S.string(80),
            "data" =>
              S.object(data_fields(type), if(update?, do: [], else: required_fields(type)))
          }

          fields =
            if update? do
              fields |> Map.put("id", S.integer(1)) |> add_text_edits(type)
            else
              fields
            end

          S.object(fields, ["type", "data"])
        end)
    }
  end

  defp add_text_edits(fields, type) do
    prose_fields = Enum.filter(~w(text description note), &Map.has_key?(data_fields(type), &1))

    if prose_fields == [] do
      fields
    else
      Map.put(
        fields,
        "text_edits",
        S.array(
          S.object(
            %{
              "field" => S.enum(prose_fields),
              "find" => S.string(),
              "replace" => S.string()
            },
            ["field", "find", "replace"]
          ),
          20,
          1
        )
      )
    end
  end

  defp required_fields("destination"), do: ~w(city_id start_day end_day)
  defp required_fields("accommodation"), do: ~w(name start_day end_day)

  defp required_fields("transfer"),
    do: ~w(transport_mode departure_city_id arrival_city_id day_index departure_time arrival_time)

  defp required_fields("activity"), do: ~w(name day_index)
  defp required_fields("bookmarked_place"), do: ~w(name)
  defp required_fields("note"), do: ~w(title)
  defp required_fields("day_expense"), do: ~w(name day_index)
  defp required_fields("expense"), do: ~w(cost)

  defp transfer_time_schema(endpoint) do
    S.string(5)
    |> Map.put(
      "description",
      "Local #{endpoint} time in HH:MM format, e.g. 09:15, matching the web form. Use day_index for the trip day."
    )
  end

  defp cost_schema,
    do: S.object(%{"amount" => S.string(30), "currency" => S.string(3)}, ["amount"])

  defp place_fields,
    do: %{
      "name" => S.string(200),
      "link" => S.string(2_000),
      "address" => S.string(500),
      "location" => location_schema(true)
    }

  defp location_schema(address?) do
    fields = %{
      "lat" => S.number(-90, 90),
      "lon" => S.number(-180, 180)
    }

    fields = if address?, do: Map.put(fields, "address", S.string(500)), else: fields

    description =
      if address?,
        do: "An address, a complete lat/lon pair, or both.",
        else: "A complete lat/lon pair. Station names use separate fields."

    fields
    |> S.object()
    |> S.nullable()
    |> Map.put(
      "description",
      description <> " Omit to preserve; null clears; supplied objects replace the location."
    )
  end

  defp named_strings(names), do: Map.new(names, &{&1, S.string()})

  defp write_fields do
    %{"request_id" => S.string(80), "dry_run" => %{"type" => "boolean"}}
  end

  defp edit_fields do
    Map.merge(write_fields(), %{"trip_id" => S.string(36), "expected_revision" => S.string(64)})
  end

  defp tool(name, description, schema, mode) do
    scope = if mode == :read, do: "travel:read", else: "travel:write"

    %{
      "name" => name,
      "description" => description,
      "inputSchema" => schema,
      "annotations" => %{
        "readOnlyHint" => mode == :read,
        "destructiveHint" => mode in [:delete, :update],
        "idempotentHint" => true,
        "openWorldHint" =>
          name in ~w(search_places upload_trip_photos upload_journal_illustration)
      },
      "securitySchemes" => [%{"type" => "oauth2", "scopes" => [scope]}]
    }
  end
end
