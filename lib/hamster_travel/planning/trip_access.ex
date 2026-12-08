defmodule HamsterTravel.Planning.TripAccess do
  @moduledoc false
  import Ecto.Query

  alias HamsterTravel.Accounts.User
  alias HamsterTravel.Planning.{Policy, Trip, Trips}
  alias HamsterTravel.Repo

  @spec search(User.t() | nil, keyword()) :: [Trip.t()]
  def search(user, opts) do
    query = Trip |> Policy.user_trip_visibility_scope(user) |> filter(opts)

    Repo.all(
      from t in query,
        order_by: [desc: t.inserted_at, asc: t.id],
        offset: ^Keyword.get(opts, :offset, 0),
        limit: ^Keyword.get(opts, :limit, 20)
    )
  end

  @spec get_visible(User.t() | nil, term(), keyword()) :: Trip.t() | nil
  def get_visible(user, id, opts) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        query = from t in Trip, where: t.id == ^id
        query = Policy.user_trip_visibility_scope(query, user)
        query = if Keyword.get(opts, :lock, false), do: lock(query, "FOR UPDATE"), else: query

        case Repo.one(query) do
          nil -> nil
          trip -> Trips.get_trip!(trip.id)
        end

      _ ->
        nil
    end
  end

  defp filter(query, opts) do
    query =
      case Keyword.get(opts, :status) do
        status when status in [nil, "all"] -> query
        "draft" -> where(query, [t], t.status == ^Trip.draft())
        "planned" -> where(query, [t], t.status == ^Trip.planned())
        "finished" -> where(query, [t], t.status == ^Trip.finished())
      end

    case Keyword.get(opts, :query) do
      value when value in [nil, ""] ->
        query

      text ->
        pattern = "%" <> String.replace(text, ["%", "_", "\\"], " ") <> "%"
        where(query, [t], ilike(t.name, ^pattern) or ilike(t.search_text, ^pattern))
    end
  end
end
