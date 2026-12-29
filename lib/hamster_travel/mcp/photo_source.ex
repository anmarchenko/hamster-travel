defmodule HamsterTravel.Mcp.PhotoSource do
  @moduledoc false

  @callback download(map(), String.t()) :: {:ok, Plug.Upload.t()} | {:error, map()}
end
