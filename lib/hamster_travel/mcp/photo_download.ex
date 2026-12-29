defmodule HamsterTravel.Mcp.PhotoDownload do
  @moduledoc false
  @behaviour HamsterTravel.Mcp.PhotoSource

  alias HamsterTravel.Utilities.PhotoUpload

  @mime_extensions %{
    "image/jpeg" => ".jpg",
    "image/png" => ".png",
    "image/webp" => ".webp",
    "image/heic" => ".heic",
    "image/heif" => ".heif"
  }

  @impl true
  def download(file, path) do
    with :ok <- validate_url(file["download_url"]),
         {:ok, device} <- File.open(path, [:write, :binary, :exclusive]) do
      try do
        File.chmod!(path, 0o600)
        fetch(file, path, device)
      after
        File.close(device)
      end
    else
      {:error, %{code: _}} = error -> error
      _ -> error("photo_download_failed", "Could not prepare the photo download")
    end
  end

  defp validate_url(url) do
    hosts =
      Application.get_env(:hamster_travel, :mcp_photo_download_hosts, ["files.oaiusercontent.com"])

    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host, port: 443, userinfo: nil, fragment: nil}}
      when is_binary(host) ->
        if String.downcase(host) in hosts,
          do: :ok,
          else:
            error(
              "invalid_arguments",
              "Photo download host is unsupported; use a ChatGPT file attachment"
            )

      _ ->
        error("invalid_arguments", "Photo attachments need a direct HTTPS download URL")
    end
  end

  defp fetch(file, path, device) do
    options = [
      url: file["download_url"],
      redirect: false,
      retry: false,
      decode_body: false,
      compressed: false,
      connect_options: [timeout: 5_000],
      receive_timeout: 15_000,
      request_timeout: 30_000,
      into: fn {:data, data}, acc -> write_chunk(data, acc, device) end
    ]

    options =
      Keyword.merge(Application.get_env(:hamster_travel, :mcp_photo_req_options, []), options)

    case Req.get(options) do
      {:ok, %{private: %{photo_error: error}}} ->
        {:error, error}

      {:ok, %{status: 200} = response} ->
        build_upload(file, path, response)

      _ ->
        error(
          "photo_download_failed",
          "Could not download photo; refresh its temporary file URL and retry"
        )
    end
  end

  defp write_chunk(data, {request, response}, device) do
    size = Map.get(response.private, :photo_bytes, 0) + byte_size(data)

    result =
      cond do
        response.status != 200 ->
          error("photo_download_failed", "Photo download returned an unsuccessful status")

        size > PhotoUpload.max_file_size() or oversized?(response) ->
          error("photo_too_large", "Each photo must be at most 25 MB")

        true ->
          IO.binwrite(device, data)
      end

    case result do
      :ok ->
        response = Req.Response.put_private(response, :photo_bytes, size)
        {:cont, {request, response}}

      {:error, %{code: _} = error} ->
        {:halt, {request, Req.Response.put_private(response, :photo_error, error)}}

      _ ->
        error = %{code: "photo_download_failed", message: "Could not write the downloaded photo"}
        {:halt, {request, Req.Response.put_private(response, :photo_error, error)}}
    end
  end

  defp oversized?(response) do
    case Req.Response.get_header(response, "content-length") do
      [value] ->
        case Integer.parse(value) do
          {size, ""} -> size > PhotoUpload.max_file_size()
          _ -> false
        end

      _ ->
        false
    end
  end

  defp build_upload(file, path, response) do
    mime =
      file["mime_type"] || List.first(Req.Response.get_header(response, "content-type")) || ""

    mime = mime |> String.split(";") |> hd() |> String.trim() |> String.downcase()
    name = file["file_name"]

    name =
      if name,
        do: name |> String.replace("\\", "/") |> Path.basename(),
        else: "photo" <> (@mime_extensions[mime] || "")

    if String.downcase(Path.extname(name)) in PhotoUpload.extensions() and
         Map.get(response.private, :photo_bytes, 0) > 0 do
      {:ok, %Plug.Upload{path: path, filename: name, content_type: mime}}
    else
      error(
        "invalid_arguments",
        "Use a nonempty JPG, PNG, WebP, HEIC or HEIF photo with a filename or image MIME type"
      )
    end
  end

  defp error(code, message), do: {:error, %{code: code, message: message}}
end
