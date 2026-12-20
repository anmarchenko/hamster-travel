defmodule HamsterTravel.Utilities.RequestLimiter do
  @moduledoc """
  Independent request limits with a rolling per-second window and a UTC daily budget.

  Start an instance with `:requests_per_second`, `:daily_budget`, and an optional `:name`.
  Pass its PID or registered name to `allow?/1` for immediate admission or `acquire/1`
  to wait for a slot. Each instance keeps its own counters.
  """
  use GenServer

  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(options) do
    %{id: Keyword.get(options, :name, __MODULE__), start: {__MODULE__, :start_link, [options]}}
  end

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(options) do
    GenServer.start_link(__MODULE__, options, Keyword.take(options, [:name]))
  end

  @spec allow?(GenServer.server()) :: boolean()
  def allow?(server), do: GenServer.call(server, :allow)

  @doc "Waits for a request slot; returns false when the daily budget is exhausted."
  @spec acquire(GenServer.server()) :: boolean()
  def acquire(server) do
    case GenServer.call(server, :acquire) do
      {:retry, milliseconds} ->
        Process.sleep(milliseconds)
        acquire(server)

      allowed? ->
        allowed?
    end
  end

  @impl true
  def init(options) do
    {:ok,
     %{
       requests_per_second: Keyword.fetch!(options, :requests_per_second),
       daily_budget: Keyword.fetch!(options, :daily_budget),
       requests: [],
       day: nil,
       day_count: 0
     }}
  end

  @impl true
  def handle_call(operation, _from, state) when operation in [:allow, :acquire] do
    now = System.monotonic_time(:millisecond)
    day = Date.utc_today()
    state = if state.day == day, do: state, else: %{state | day: day, day_count: 0}
    requests = Enum.filter(state.requests, &(&1 > now - 1_000))
    state = Map.put(state, :requests, requests)

    cond do
      state.day_count >= state.daily_budget || state.requests_per_second <= 0 ->
        {:reply, false, state}

      length(requests) < state.requests_per_second ->
        {:reply, true, %{state | requests: [now | requests], day_count: state.day_count + 1}}

      operation == :acquire ->
        {:reply, {:retry, max(List.last(requests) + 1_000 - now, 1)}, state}

      true ->
        {:reply, false, state}
    end
  end
end
