defmodule HamsterTravel.Planning.Photos do
  @moduledoc false

  require Logger

  import Ecto.Query

  alias HamsterTravel.Planning.{
    Accommodation,
    Activity,
    Photo,
    PhotoFile,
    Policy,
    PubSub,
    Transfer,
    Trip
  }

  alias HamsterTravel.Repo
  alias HamsterTravel.Utilities.PhotoUpload

  @entities %{
    "activity" => {Activity, :activity_id},
    "transfer" => {Transfer, :transfer_id},
    "accommodation" => {Accommodation, :accommodation_id}
  }

  @spec list(Trip.t()) :: [Photo.t()]
  def list(trip) do
    Repo.all(
      from p in Photo, where: p.trip_id == ^trip.id, order_by: [asc: p.inserted_at, asc: p.id]
    )
  end

  @spec add(Trip.t(), struct() | nil, String.t(), term(), Plug.Upload.t()) ::
          {:ok, Photo.t()} | {:error, term()}
  def add(trip, user, type, id, upload) do
    with :ok <- authorize(trip, user),
         {:ok, entity, key} <- entity(trip, type, id),
         :ok <- validate_upload(upload) do
      photo =
        %Photo{trip_id: trip.id, storage_key: Ecto.UUID.generate()} |> Map.put(key, entity.id)

      store(photo, upload)
    end
    |> PubSub.broadcast([:photo, :created], trip.id)
  end

  @spec delete(Trip.t(), struct() | nil, term()) :: {:ok, Photo.t()} | {:error, term()}
  def delete(trip, user, id) do
    with :ok <- authorize(trip, user),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         %Photo{} = photo <- Repo.get_by(Photo, id: uuid, trip_id: trip.id) do
      # Stored images also serve copied trips and restorable trip snapshots.
      Repo.delete(photo)
    else
      nil -> {:error, :not_found}
      :error -> {:error, :not_found}
      error -> error
    end
    |> PubSub.broadcast([:photo, :deleted], trip.id)
  end

  @spec entity(Trip.t(), String.t(), term()) :: {:ok, struct(), atom()} | {:error, atom()}
  def entity(trip, type, id) do
    with {schema, key} <- Map.get(@entities, type),
         {:ok, id} when is_integer(id) and id > 0 <- Ecto.Type.cast(:id, id),
         %{} = entity <- Repo.get_by(schema, id: id, trip_id: trip.id) do
      {:ok, entity, key}
    else
      _ -> {:error, :not_found}
    end
  end

  @spec for_entity([Photo.t()], String.t(), integer()) :: [Photo.t()]
  def for_entity(photos, type, id) do
    case Map.get(@entities, type) do
      {_schema, key} -> Enum.filter(photos, &(Map.get(&1, key) == id))
      _ -> []
    end
  end

  @spec url(Photo.t(), atom()) :: String.t()
  def url(photo, version), do: PhotoFile.url({photo.file, photo}, version)

  @spec discard_upload(Photo.t()) :: :ok
  def discard_upload(photo) do
    unless Repo.exists?(from p in Photo, where: p.storage_key == ^photo.storage_key) do
      PhotoFile.delete({photo.file.file_name, photo})
    end

    :ok
  end

  @spec snapshot(integer(), atom()) :: [map()]
  def snapshot(id, key) do
    Photo
    |> where([p], field(p, ^key) == ^id)
    |> order_by([p], asc: p.inserted_at, asc: p.id)
    |> Repo.all()
    |> Enum.map(fn photo ->
      %{"storage_key" => photo.storage_key, "file_name" => photo.file.file_name}
    end)
  end

  @spec restore(struct(), atom(), [map()]) :: :ok
  def restore(entity, key, photos) do
    Enum.each(photos, fn photo ->
      %Photo{
        trip_id: entity.trip_id,
        storage_key: photo["storage_key"],
        file: %{file_name: photo["file_name"], updated_at: nil}
      }
      |> Map.put(key, entity.id)
      |> Repo.insert!()
    end)
  end

  @spec copy_entity(integer(), struct(), atom()) :: :ok
  def copy_entity(source_id, entity, key), do: restore(entity, key, snapshot(source_id, key))

  defp authorize(trip, user) do
    case Repo.get(Trip, trip.id) do
      %Trip{} = current ->
        if Policy.authorized?(:edit, current, user), do: :ok, else: {:error, :unauthorized}

      _ ->
        {:error, :not_found}
    end
  end

  defp validate_upload(upload) do
    with {:ok, stat} <- File.stat(upload.path),
         true <- stat.size > 0 and stat.size <= PhotoUpload.max_file_size(),
         true <- String.downcase(Path.extname(upload.filename)) in PhotoUpload.extensions() do
      :ok
    else
      _ -> {:error, :invalid_upload}
    end
  end

  defp store(photo, upload) do
    case PhotoFile.store({upload, photo}) do
      {:ok, file} ->
        changeset =
          photo
          |> Ecto.Changeset.change(file: %{file_name: file, updated_at: nil})
          |> Ecto.Changeset.foreign_key_constraint(:trip_id)
          |> Ecto.Changeset.foreign_key_constraint(:activity_id)
          |> Ecto.Changeset.foreign_key_constraint(:transfer_id)
          |> Ecto.Changeset.foreign_key_constraint(:accommodation_id)

        case Repo.insert(changeset) do
          {:ok, saved} ->
            {:ok, saved}

          {:error, reason} ->
            log_upload_failure(photo, upload, :database, reason)
            PhotoFile.delete({file, photo})
            {:error, reason}
        end

      {:error, reason} ->
        log_upload_failure(photo, upload, :store, reason)
        PhotoFile.delete({upload.filename, photo})
        {:error, reason}
    end
  end

  defp log_upload_failure(photo, upload, stage, reason) do
    Logger.error(
      "Photo upload failed: stage=#{stage} trip_id=#{photo.trip_id} " <>
        "storage_key=#{photo.storage_key} file=#{inspect(upload.filename)} " <>
        "content_type=#{inspect(upload.content_type)} " <>
        "reason=#{inspect(loggable_reason(reason), limit: 20, printable_limit: 2000)}"
    )
  end

  defp loggable_reason(reasons) when is_list(reasons), do: Enum.map(reasons, &loggable_reason/1)
  defp loggable_reason({:http_error, status, %{body: body}}), do: {:http_error, status, body}
  defp loggable_reason(%Ecto.Changeset{errors: errors}), do: errors
  defp loggable_reason(reason), do: reason
end
