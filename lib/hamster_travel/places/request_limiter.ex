defmodule HamsterTravel.Places.RequestLimiter do
  @moduledoc false
  use GenServer

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(options) do
    GenServer.start_link(__MODULE__, options, name: Keyword.get(options, :name, __MODULE__))
  end

  @spec allow?(GenServer.server()) :: boolean()
  def allow?(server \\ __MODULE__), do: GenServer.call(server, :allow)

  @impl true
  def init(options),
    do: {:ok, %{options: options, second: nil, second_count: 0, day: nil, day_count: 0}}

  @impl true
  def handle_call(:allow, _from, state) do
    second = System.monotonic_time(:second)
    day = Date.utc_today()
    state = if state.second == second, do: state, else: %{state | second: second, second_count: 0}
    state = if state.day == day, do: state, else: %{state | day: day, day_count: 0}
    config = Keyword.merge(Application.get_env(:hamster_travel, :places, []), state.options)

    allowed? =
      state.second_count < config[:requests_per_second] && state.day_count < config[:daily_budget]

    state =
      if allowed?,
        do: %{state | second_count: state.second_count + 1, day_count: state.day_count + 1},
        else: state

    {:reply, allowed?, state}
  end
end
