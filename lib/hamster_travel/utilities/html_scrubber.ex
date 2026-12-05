defmodule HamsterTravel.Utilities.HtmlScrubber do
  use HtmlSanitizeEx

  allow_tag_with_uri_attributes("a", ["href"], ["http", "https", "mailto"])
  allow_tag_with_these_attributes("a", ["target", "rel", "class"])

  def scrub_attributes("a", attributes) do
    attributes =
      attributes
      |> Enum.map(&scrub_attribute("a", &1))
      |> Enum.reject(&is_nil/1)

    href = List.keyfind(attributes, "href", 0, {"href", ""}) |> elem(1)

    if URI.parse(href).host do
      rel = List.keyfind(attributes, "rel", 0, {"rel", ""}) |> elem(1)
      rel = (String.split(rel) ++ ["noopener", "noreferrer"]) |> Enum.uniq() |> Enum.join(" ")

      attributes
      |> List.keystore("target", 0, {"target", "_blank"})
      |> List.keystore("rel", 0, {"rel", rel})
    else
      attributes
    end
  end

  allow_tag_with_uri_attributes("img", ["src"], ["http", "https", "data"])
  allow_tag_with_these_attributes("img", ["class", "alt", "title", "width", "height"])

  # YouTube embeds
  allow_tag_with_uri_attributes("iframe", ["src"], ["http", "https"])

  allow_tag_with_these_attributes("iframe", [
    "class",
    "width",
    "height",
    "frameborder",
    "allowfullscreen"
  ])

  # Text formatting
  allow_tag_with_these_attributes("p", ["class"])
  allow_tag_with_these_attributes("span", ["class"])
  allow_tag_with_these_attributes("br", [])
  allow_tag_with_these_attributes("strong", [])
  allow_tag_with_these_attributes("b", [])
  allow_tag_with_these_attributes("em", [])
  allow_tag_with_these_attributes("i", [])
  allow_tag_with_these_attributes("u", [])
  allow_tag_with_these_attributes("s", [])
  allow_tag_with_these_attributes("strike", [])
  allow_tag_with_these_attributes("blockquote", [])
  allow_tag_with_these_attributes("code", [])
  allow_tag_with_these_attributes("pre", [])
  allow_tag_with_these_attributes("h1", [])
  allow_tag_with_these_attributes("h2", [])
  allow_tag_with_these_attributes("h3", [])
  allow_tag_with_these_attributes("h4", [])
  allow_tag_with_these_attributes("h5", [])
  allow_tag_with_these_attributes("h6", [])
  allow_tag_with_these_attributes("hr", [])
  allow_tag_with_these_attributes("div", ["class"])

  # Lists and Tasks
  allow_tag_with_these_attributes("ul", ["class", "data-task-list", "data-type"])
  allow_tag_with_these_attributes("ol", ["class", "start"])
  allow_tag_with_these_attributes("li", ["class", "data-checked", "data-type"])
  allow_tag_with_these_attributes("label", [])
  allow_tag_with_these_attributes("input", ["type", "checked", "disabled"])
end
