defmodule HamsterTravel.Planning.PhotoFile do
  use Waffle.Definition
  use Waffle.Ecto.Definition

  alias HamsterTravel.Utilities.PhotoUpload

  @async false
  @versions [:original, :display, :thumb]

  def validate({file, _scope}) do
    file.file_name
    |> Path.extname()
    |> String.downcase()
    |> then(&(&1 in PhotoUpload.extensions()))
  end

  def transform(:original, _scope), do: :noaction

  def transform(version, _scope) when version in [:display, :thumb] do
    if Application.get_env(:hamster_travel, :waffle_skip_processing, false) do
      :noaction
    else
      size = if version == :thumb, do: "160x160^", else: "2048x2048>"
      options = ~w(-strip -thumbnail) ++ [size]

      options =
        if version == :thumb, do: options ++ ~w(-gravity center -extent 160x160), else: options

      PhotoUpload.jpeg_transform(options ++ ~w(-quality 85))
    end
  end

  def filename(version, _scope), do: "photo_#{version}"
  def storage_dir(_version, {_file, photo}), do: "uploads/trips/photos/#{photo.storage_key}"

  def s3_object_headers(version, {file, _scope}) do
    type = if version == :original, do: MIME.from_path(file.file_name), else: "image/jpeg"
    [content_type: type, cache_control: "public, max-age=31536000"]
  end
end
