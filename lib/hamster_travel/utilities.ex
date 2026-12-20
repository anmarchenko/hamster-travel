defmodule HamsterTravel.Utilities do
  @moduledoc "Shared infrastructure used by domain contexts and the web interface."
  use Boundary,
    deps: [HamsterTravel.Repo],
    exports: [
      Collections,
      Dates,
      EctoNameSlug,
      EctoOrdered,
      Gettext,
      HtmlScrubber,
      PhotoUpload,
      RequestLimiter,
      Result
    ]

  @spec public_url() :: String.t()
  def public_url, do: Application.fetch_env!(:hamster_travel, :public_url)
end
