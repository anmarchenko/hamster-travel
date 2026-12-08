defmodule HamsterTravel.MixTasks do
  @moduledoc false
  use Boundary, top_level?: true, deps: [HamsterTravel, HamsterTravel.Release]
end
