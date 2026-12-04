defmodule Mix.Tasks.Mcp.Spec do
  @moduledoc "Export the exact MCP tools/list result as JSON. Usage: mix mcp.spec --output docs/mcp-tools.json"
  use Mix.Task

  @shortdoc "Export the MCP tool schemas"
  @requirements ["compile"]

  @impl true
  def run(args) do
    {opts, _, _} = OptionParser.parse(args, strict: [output: :string])
    json = Jason.encode!(%{tools: HamsterTravel.Mcp.Catalog.tools()}, pretty: true) <> "\n"

    case opts[:output] do
      nil -> Mix.shell().info(json)
      path -> File.write!(path, json)
    end
  end
end
