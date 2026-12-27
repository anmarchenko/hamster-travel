defmodule HamsterTravel.Planning.BookmarkedPlaces do
  @moduledoc false

  import Ecto.Query
  alias HamsterTravel.Planning.{BookmarkedPlace, Common, MapPlace, Policy, PubSub, Trip}
  alias HamsterTravel.Repo

  def list(%{id: trip_id}) do
    from(p in BookmarkedPlace, where: p.trip_id == ^trip_id, order_by: p.id)
    |> Repo.all()
    |> Repo.preload(:location)
  end

  def create(trip, user, attrs) do
    with :ok <- authorize(trip, user) do
      %BookmarkedPlace{trip_id: trip.id}
      |> BookmarkedPlace.changeset(attrs)
      |> Repo.insert()
      |> Common.preload_after_db_call(&Repo.preload(&1, :location))
      |> PubSub.broadcast([:bookmarked_place, :created], trip.id)
    end
  end

  def update(trip, user, id, attrs) do
    with :ok <- authorize(trip, user),
         %BookmarkedPlace{} = place <- find(trip, id) do
      place
      |> BookmarkedPlace.changeset(attrs)
      |> Repo.update(stale_error_field: :id)
      |> Common.preload_after_db_call(&Repo.preload(&1, :location))
      |> PubSub.broadcast([:bookmarked_place, :updated], trip.id)
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  def delete(trip, user, id) do
    with :ok <- authorize(trip, user),
         %BookmarkedPlace{} = place <- find(trip, id) do
      Repo.delete(place, stale_error_field: :id)
      |> PubSub.broadcast([:bookmarked_place, :deleted], trip.id)
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  def from_map(trip, user, place) do
    with :ok <- authorize(trip, user),
         {:ok, attrs} <- MapPlace.params(place) do
      attrs = attrs |> Map.drop(["link"]) |> Map.put("description", place["bookmark_description"])
      existing = trip |> list() |> Enum.find(&MapPlace.same_place?(&1, attrs))
      if existing, do: {:ok, existing}, else: create(trip, user, attrs)
    else
      :error -> {:error, :invalid_place}
      error -> error
    end
  end

  defp find(trip, id) when is_integer(id) and id > 0,
    do: Repo.get_by(BookmarkedPlace, id: id, trip_id: trip.id) |> Repo.preload(:location)

  defp find(_, _), do: nil

  defp authorize(trip, user) do
    case Repo.get(Trip, trip.id) do
      nil -> {:error, :not_found}
      trip -> if Policy.authorized?(:edit, trip, user), do: :ok, else: {:error, :unauthorized}
    end
  end
end
