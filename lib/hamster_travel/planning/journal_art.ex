defmodule HamsterTravel.Planning.JournalArt do
  @moduledoc "Immutable WebP illustrations in application storage, independent of trip photos."
  use Waffle.Definition

  @versions [:original]
  @async false

  def filename(:original, _), do: "art"
  def storage_dir(:original, {_, key}), do: "uploads/trips/journals/#{key}"

  def s3_object_headers(:original, _),
    do: [content_type: "image/webp", cache_control: "public, max-age=31536000, immutable"]

  def put(key, bytes), do: store({%{binary: bytes, filename: "art.webp"}, key})
  def src(key), do: url({"art.webp", key}, :original)
  def discard(key), do: delete({"art.webp", key})
end
