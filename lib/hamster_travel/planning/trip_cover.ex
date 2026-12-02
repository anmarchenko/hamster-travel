defmodule HamsterTravel.Planning.TripCover do
  use Waffle.Definition
  use Waffle.Ecto.Definition

  alias HamsterTravel.Utilities.PhotoUpload

  @async false
  @versions [:original, :hero, :card]
  @extension_whitelist PhotoUpload.extensions()

  def validate({file, _scope}) do
    extension =
      file
      |> file_name()
      |> Path.extname()
      |> String.downcase()

    Enum.member?(@extension_whitelist, extension)
  end

  def transform(:original, _scope), do: :noaction

  def transform(version, _scope) when version in [:hero, :card] do
    if skip_processing?() do
      :noaction
    else
      case version do
        :hero ->
          PhotoUpload.jpeg_transform(~w(-strip -thumbnail 960x540))

        :card ->
          PhotoUpload.jpeg_transform(~w(-strip -thumbnail 256x256))
      end
    end
  end

  def filename(version, _scope), do: "cover_#{version}"

  def storage_dir(_version, {_file, trip}) do
    "uploads/trips/#{trip.id}/cover"
  end

  def s3_object_headers(:original, {file, _scope}) do
    [
      content_type: MIME.from_path(file_name(file)),
      cache_control: "public, max-age=31536000"
    ]
  end

  def s3_object_headers(version, _scope) when version in [:hero, :card] do
    [
      content_type: "image/jpeg",
      cache_control: "public, max-age=31536000"
    ]
  end

  @doc """
  Returns true when cover value contains a usable file name.
  """
  @spec present?(any()) :: boolean()
  def present?(%{file_name: name}) when is_binary(name), do: name != ""
  def present?(%{"file_name" => name}) when is_binary(name), do: name != ""
  def present?(name) when is_binary(name), do: name != ""
  def present?(_), do: false

  defp file_name(%{file_name: name}) when is_binary(name), do: name
  defp file_name(%{filename: name}) when is_binary(name), do: name
  defp file_name(_file), do: ""

  defp skip_processing? do
    Application.get_env(:hamster_travel, :waffle_skip_processing, false)
  end
end
