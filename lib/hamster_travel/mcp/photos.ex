defmodule HamsterTravel.Mcp.Photos do
  @moduledoc false

  alias HamsterTravel.{Geo, Planning, Repo}
  alias HamsterTravel.Mcp.PhotoDownload

  @state_key {__MODULE__, :uploads}

  @spec with_uploads((-> term())) :: term()
  def with_uploads(fun) do
    previous =
      Process.put(@state_key, %{paths: [], photos: [], illustrations: [], committed: false})

    try do
      result = fun.()

      if match?({:ok, {:written, _, _}}, result) do
        Process.put(@state_key, %{Process.get(@state_key) | committed: true})
      end

      result
    after
      state = Process.get(@state_key)

      unless state.committed do
        Enum.each(state.photos, &Planning.discard_photo_upload/1)
        Enum.each(state.illustrations, &Planning.JournalArt.discard/1)
      end

      Enum.each(state.paths, &File.rm/1)
      if previous, do: Process.put(@state_key, previous), else: Process.delete(@state_key)
    end
  end

  @spec fingerprint_args(map()) :: map()
  def fingerprint_args(args) do
    Map.update!(args, "photos", fn files -> Enum.map(files, &Map.delete(&1, "download_url")) end)
  end

  @spec upload(Planning.Trip.t(), struct(), map()) :: [map()]
  def upload(trip, user, args) do
    case Planning.photo_entity(trip, args["entity_type"], args["entity_id"]) do
      {:ok, _, _} -> :ok
      _ -> fail("not_found", "Photo target was not found in this trip")
    end

    files = args["photos"]
    ids = Enum.map(files, & &1["file_id"])

    if Enum.any?(ids, &(String.trim(&1) == "")) or Enum.uniq(ids) != ids,
      do: fail("invalid_arguments", "Each photo needs a unique, nonempty file_id")

    files
    |> Enum.with_index()
    |> Enum.map(fn {file, index} ->
      path = Path.join(System.tmp_dir!(), "hamster-mcp-photo-#{Ecto.UUID.generate()}")
      track(:paths, path)
      source = Application.get_env(:hamster_travel, :mcp_photo_source, PhotoDownload)

      with {:ok, upload} <- source.download(file, path),
           {:ok, photo} <-
             Planning.add_photo(trip, user, args["entity_type"], args["entity_id"], upload) do
        track(:photos, photo)
        for_mcp(photo, trip)
      else
        {:error, %{code: _} = error} -> Repo.rollback(Map.put(error, :index, index))
        {:error, :unauthorized} -> fail("forbidden", "Trip is read-only for this account", index)
        {:error, :not_found} -> fail("not_found", "Photo target was removed", index)
        {:error, _} -> fail("photo_upload_failed", "Could not process or store this photo", index)
      end
    end)
  end

  @spec for_mcp(Planning.Photo.t(), Planning.Trip.t()) :: map()
  def for_mcp(photo, trip) do
    {type, record} = entity(photo, trip)

    %{
      id: photo.id,
      file_name: photo.file.file_name,
      url: Planning.photo_url(photo, :display),
      thumbnail_url: Planning.photo_url(photo, :thumb),
      entity: %{type: type, id: record.id, name: entity_name(type, record)}
    }
  end

  @spec in_days?(Planning.Photo.t(), [integer()], Planning.Trip.t()) :: boolean()
  def in_days?(photo, days, trip) do
    case entity(photo, trip) do
      {"accommodation", record} -> Enum.any?(days, &(&1 in record.start_day..record.end_day))
      {_, record} -> record.day_index in days
    end
  end

  defp entity(%{activity_id: id}, trip) when not is_nil(id),
    do: {"activity", Enum.find(trip.activities, &(&1.id == id))}

  defp entity(%{transfer_id: id}, trip) when not is_nil(id),
    do: {"transfer", Enum.find(trip.transfers, &(&1.id == id))}

  defp entity(%{accommodation_id: id}, trip),
    do: {"accommodation", Enum.find(trip.accommodations, &(&1.id == id))}

  defp entity_name("transfer", record) do
    route = "#{Geo.city_name(record.departure_city)} → #{Geo.city_name(record.arrival_city)}"

    Enum.reject([route, record.carrier, record.vessel_number], &(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  defp entity_name(_type, record), do: record.name

  def track_illustration(key), do: track(:illustrations, key)

  defp track(field, value) do
    Process.put(@state_key, Map.update!(Process.get(@state_key), field, &[value | &1]))
  end

  defp fail(code, message, index \\ nil),
    do: Repo.rollback(%{code: code, message: message, index: index})
end
