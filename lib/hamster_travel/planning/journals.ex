defmodule HamsterTravel.Planning.Journals do
  @moduledoc false
  import Ecto.Query

  alias HamsterTravel.Accounts
  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Planning.{Destinations, Journal, JournalEntry, Photo, Trip, TripParticipant}
  alias HamsterTravel.Repo

  @volume_order [asc: :start_date, asc: :inserted_at, asc: :id]

  defp shelf(%User{id: id}) do
    joined = from p in TripParticipant, where: p.user_id == ^id, select: p.trip_id

    from t in Trip,
      where: t.status == ^Trip.finished() and (t.author_id == ^id or t.id in subquery(joined)),
      order_by: ^@volume_order
  end

  def list(user), do: preload_volumes(shelf(user))

  def list(user, ids) do
    from(t in shelf(user), where: t.id in ^ids)
    |> preload_volumes()
  end

  def country_index(user, iso) do
    destinations =
      from t in Trip, join: c in assoc(t, :cities), where: c.country_code == ^iso, select: t.id

    # Number the whole shelf before filtering so the same trip keeps its volume number in every guide.
    numbered =
      from t in shelf(user),
        windows: [volume: [order_by: ^@volume_order]],
        select: %{id: t.id, number: over(row_number(), :volume)}

    Repo.all(
      from v in subquery(numbered),
        where: v.id in subquery(destinations),
        order_by: [desc: v.number],
        select: {v.id, v.number}
    )
  end

  defp preload_volumes(query) do
    query
    |> Repo.all()
    |> Repo.preload([:journal, destinations: Destinations.preloading_query()])
  end

  def fetch!(user, slug) do
    trip =
      user
      |> shelf()
      |> Repo.get_by!(slug: slug)
      |> Repo.preload([
        :journal,
        destinations: Destinations.preloading_query(),
        activities:
          from(a in HamsterTravel.Planning.Activity, order_by: [asc: a.rank, asc: a.id]),
        transfers: [:departure_city, :arrival_city],
        accommodations: [],
        photos: from(p in Photo, order_by: [asc: p.inserted_at, asc: p.id])
      ])

    {trip, entries(trip, user)}
  end

  def for_edit(user, id, lock) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         query = if(lock, do: from(t in shelf(user), lock: "FOR UPDATE"), else: shelf(user)),
         %Trip{} = trip <- Repo.get(query, uuid) do
      {trip, Repo.get(Journal, uuid) || %Journal{trip_id: uuid}, entries(trip, user)}
    else
      _ -> nil
    end
  end

  def put!(%Journal{} = journal) do
    Repo.insert!(journal,
      conflict_target: :trip_id,
      on_conflict: {:replace, [:document, :illustrations, :updated_at]}
    )
  end

  defp entries(trip, user) do
    Repo.all(
      from j in JournalEntry,
        where: j.trip_id == ^trip.id and j.user_id == ^user.id,
        select: {j.day_index, j.body}
    )
    |> Map.new()
  end

  def write(user, trip_id, day, body) when is_binary(body) and is_integer(day) and day >= 0 do
    case Repo.transaction(fn -> write_locked(user, trip_id, day, body) end) do
      {:ok, result} -> result
      {:error, _} -> :error
    end
  end

  def write(_, _, _, _), do: :error

  defp write_locked(user, trip_id, day, body) do
    locked = from t in shelf(user), lock: "FOR UPDATE"

    with %Trip{duration: duration} when day < duration <- Repo.get(locked, trip_id),
         text = String.trim(body),
         true <- String.length(text) <= 2000 do
      save(%JournalEntry{trip_id: trip_id, user_id: user.id, day_index: day, body: text})
    else
      _ -> :error
    end
  end

  defp save(%JournalEntry{body: ""} = entry) do
    JournalEntry
    |> where(trip_id: ^entry.trip_id, user_id: ^entry.user_id, day_index: ^entry.day_index)
    |> Repo.delete_all()

    :ok
  end

  defp save(entry) do
    Repo.insert!(entry,
      on_conflict: {:replace, [:body, :updated_at]},
      conflict_target: [:trip_id, :user_id, :day_index]
    )

    :ok
  end

  def volume_snapshot(trip) do
    if journal = Repo.get(Journal, trip.id) do
      %{"document" => journal.document, "illustrations" => journal.illustrations}
    end
  end

  def restore_volume(_trip, nil), do: :ok

  def restore_volume(trip, data) do
    put!(%Journal{
      trip_id: trip.id,
      document: data["document"],
      illustrations: data["illustrations"]
    })
  end

  def snapshot(trip) do
    Repo.all(
      from j in JournalEntry,
        where: j.trip_id == ^trip.id,
        select: %{
          "user_id" => j.user_id,
          "body" => j.body,
          "day_index" => j.day_index
        }
    )
  end

  def restore(trip, entries) do
    authors =
      entries |> Enum.map(& &1["user_id"]) |> Accounts.list_users_by_ids() |> MapSet.new(& &1.id)

    for entry <- entries, MapSet.member?(authors, entry["user_id"]) do
      Repo.insert!(%JournalEntry{
        trip_id: trip.id,
        user_id: entry["user_id"],
        day_index: entry["day_index"],
        body: entry["body"]
      })
    end
  end
end
