defmodule HamsterTravel.Mcp.JournalUpload do
  @moduledoc false

  alias HamsterTravel.Mcp.{PhotoDownload, Photos}
  alias HamsterTravel.Planning.JournalArt
  alias HamsterTravel.Repo

  def upload(args) do
    path = Path.join(System.tmp_dir!(), "journal-#{Ecto.UUID.generate()}")

    try do
      input(args, path)
      bytes = convert(path)
      key = Ecto.UUID.generate()

      unless args["dry_run"] do
        Photos.track_illustration(key)

        case JournalArt.put(key, bytes) do
          {:ok, _} -> :ok
          _ -> Repo.rollback(%{code: "upload_failed", message: "Could not save artwork"})
        end
      end

      key
    after
      File.rm(path)
      File.rm(path <> ".webp")
    end
  end

  defp input(%{"files" => [_], "image_base64" => _}, _), do: invalid()

  defp input(%{"files" => [attachment]}, path) do
    if String.trim(attachment["file_id"]) == "", do: invalid()

    case PhotoDownload.download(attachment, path) do
      {:ok, _} -> :ok
      {:error, error} -> Repo.rollback(error)
    end
  end

  defp input(%{"image_base64" => base64}, path) do
    with {:ok, data} <- Base.decode64(base64), :ok <- File.write(path, data, [:exclusive]) do
      :ok
    else
      _ -> invalid()
    end
  end

  defp input(_, _), do: invalid()

  defp convert(path) do
    header = File.open!(path, [:read, :binary], &IO.binread(&1, 12))

    format =
      case header do
        <<255, 216, 255, _::binary>> -> "jpeg"
        <<137, "PNG", 13, 10, 26, 10, _::binary>> -> "png"
        <<"RIFF", _::32, "WEBP">> -> "webp"
        _ -> invalid()
      end

    opts = ~w(-limit memory 96MiB -limit map 128MiB -limit disk 256MiB -limit time 20)
    transform = ~w(-auto-orient -strip -thumbnail 2048x2048> -quality 92)

    case System.cmd("convert", opts ++ ["#{format}:#{path}[0]"] ++ transform ++ [path <> ".webp"],
           stderr_to_stdout: true
         ) do
      {_, 0} -> File.read!(path <> ".webp")
      _ -> invalid()
    end
  end

  defp invalid,
    do:
      Repo.rollback(%{
        code: "invalid_arguments",
        message: "Supply one valid JPEG, PNG or WebP attachment or base64 image"
      })
end
