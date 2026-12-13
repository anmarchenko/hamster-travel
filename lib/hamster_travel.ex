defmodule HamsterTravel do
  @moduledoc """
  HamsterTravel keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """

  use Boundary,
    deps: [HamsterTravel.Repo],
    exports: [
      {Accounts, :all},
      {Geo, :all},
      {Mcp, :all},
      {Packing, :all},
      {Planning, :all},
      {Places, :all},
      {Social, :all},
      {Utilities, :all},
      Health
    ]
end
