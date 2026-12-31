defmodule HamsterTravel.Mcp.Journals do
  @moduledoc "Revision-checked updates of shared spreads and the caller's own memories."

  alias HamsterTravel.Mcp.{JournalUpload, Records}
  alias HamsterTravel.Planning.{JournalArt, Journals}
  alias HamsterTravel.Repo

  @missing %{code: "not_found", message: "Finished trip not found"}
  @keys ~r/^[a-z][a-z0-9_-]{0,59}\z/

  def read(user, args) do
    case Journals.for_edit(user, args["trip_id"], false) do
      nil ->
        {:error, @missing}

      {trip, journal, memories} ->
        result =
          summary(trip, journal, memories)
          |> Map.merge(%{
            trip: Records.summary(trip),
            document: journal.document,
            illustrations:
              Map.new(journal.illustrations, fn {name, key} -> {name, JournalArt.src(key)} end)
          })

        private = for {day, body} <- Enum.sort(memories), do: %{day_index: day, body: body}
        {:ok, if(args["include_memories"], do: Map.put(result, :memories, private), else: result)}
    end
  end

  def authorize!(user, args) do
    Journals.for_edit(user, args["trip_id"], true) || Repo.rollback(@missing)
  end

  def write(user, name, args) do
    {trip, journal, memories} = authorize!(user, args)

    if revision(trip, journal, memories) != args["expected_revision"] do
      Repo.rollback(%{
        code: "revision_conflict",
        message: "Read get_journal again before editing"
      })
    end

    updated =
      case name do
        "upload_journal_illustration" ->
          key!(args["name"])

          if map_size(journal.illustrations) >= 160 and
               !Map.has_key?(journal.illustrations, args["name"]),
             do: invalid("Too many illustrations")

          %{
            journal
            | illustrations:
                Map.put(journal.illustrations, args["name"], JournalUpload.upload(args))
          }

        "save_journal" ->
          apply_changes(journal, args["changes"], trip.duration)
      end

    saved = Journals.put!(updated)
    edits = get_in(args, ["changes", "memories"]) || []
    unique!(Enum.map(edits, & &1["day_index"]))

    for edit <- edits do
      if Journals.write(user, trip.id, edit["day_index"], edit["body"]) != :ok,
        do: invalid("Invalid memory day")
    end

    {_, _, current} = Journals.for_edit(user, trip.id, false)
    {trip, summary(trip, saved, current)}
  end

  defp revision(trip, journal, entries) do
    data =
      {trip.id, trip.duration, trip.start_date, journal.document, journal.illustrations, entries}

    :crypto.hash(:sha256, :erlang.term_to_binary(data, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  defp summary(trip, journal, entries) do
    %{
      trip_id: trip.id,
      url: HamsterTravel.Utilities.public_url() <> "/journals/" <> trip.slug,
      revision: revision(trip, journal, entries),
      illustrations_count: map_size(journal.illustrations),
      days_count: length(journal.document["days"] || []),
      discoveries_count: length(journal.document["discoveries"] || [])
    }
  end

  defp apply_changes(journal, changes, duration) do
    if changes == %{}, do: invalid("Supply journal changes")
    art = Map.drop(journal.illustrations, changes["remove_illustrations"] || [])

    doc =
      journal.document
      |> Map.merge(Map.take(changes, ~w(title opening cover photo_art)))
      |> Map.reject(fn {_, value} -> is_nil(value) end)
      |> upsert(changes, "days", "day_index")
      |> upsert(changes, "discoveries", "key")

    validate!(doc, art, duration)
    %{journal | document: doc, illustrations: art}
  end

  defp upsert(doc, changes, section, field) do
    items = changes[section] || []
    removed = changes["remove_" <> section] || []
    keys = Enum.map(items, & &1[field]) ++ removed
    unique!(keys)
    retained = Enum.reject(doc[section] || [], &(&1[field] in keys))
    sorted = Enum.sort_by(retained ++ items, &{&1["day_index"], &1["position"] || 0, &1["key"]})
    Map.put(doc, section, sorted)
  end

  def validate!(doc, art, duration) do
    opening = doc["opening"] || %{}
    discoveries = doc["discoveries"] || []
    days = doc["days"] || []

    if length(discoveries) > 60 or byte_size(Jason.encode!(doc)) > 500_000,
      do: invalid("Journal too large")

    keys = Enum.map(discoveries, & &1["key"])
    Enum.each(keys, &discovery_key!/1)
    Enum.each([doc["cover"], doc["photo_art"]], &art!(&1, art))

    Enum.each([opening | days ++ discoveries], &validate_page!(&1, art, keys, duration))
    validate_map!(opening, duration)
  end

  defp validate_page!(page, art, keys, duration) do
    check_day!(page, duration)
    Enum.each([page["left"], page["right"]], &art!(&1, art))
    if page["link"] && page["link"] not in keys, do: invalid("Missing discovery link")
    if page["source"], do: url!(page["source"])
    for source <- page["sources"] || [], do: url!(source["url"])
  end

  defp validate_map!(opening, duration) do
    for stop <- opening["stops"] || [], do: check_day!(stop, duration)

    for label <- opening["labels"] || [] do
      check_day!(label, duration)

      if is_nil(label["text"]) == is_nil(label["day_index"]),
        do: invalid("Map labels need text or day_index")
    end
  end

  defp check_day!(%{"day_index" => day}, duration) when day >= duration,
    do: invalid("Day outside trip")

  defp check_day!(_, _), do: :ok

  defp unique!(keys) do
    if keys != Enum.uniq(keys), do: invalid("Duplicate journal key")
  end

  defp key!(value) do
    unless value =~ @keys, do: invalid("Use a lowercase key starting with a letter")
  end

  defp discovery_key!(value) do
    key!(value)

    if String.starts_with?(value, ["day-", "photos-"]) or value == "route",
      do: invalid("Reserved page key")
  end

  defp art!(nil, _), do: :ok

  defp art!(name, art) do
    unless Map.has_key?(art, name), do: invalid("Missing illustration: #{name}")
  end

  defp url!(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host, userinfo: nil}}
      when is_binary(host) and host != "" ->
        :ok

      _ ->
        invalid("Sources require HTTPS links")
    end
  end

  defp invalid(message), do: Repo.rollback(%{code: "invalid_arguments", message: message})
end
