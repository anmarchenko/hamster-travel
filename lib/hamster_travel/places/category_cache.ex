defmodule HamsterTravel.Places.CategoryCache do
  @moduledoc false
  use GenServer

  @ttl 3_600
  @limit 2_000

  def start_link(_options), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @spec get(String.t()) :: {:ok, String.t() | nil} | :miss
  def get(id) do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, {:get, id}), else: :miss
  end

  @spec put(String.t(), String.t() | nil) :: :ok
  def put(id, category) do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, {:put, id, category})
    :ok
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:get, id}, _from, state) do
    now = System.monotonic_time(:second)

    case Map.get(state, id) do
      {category, expires} when expires > now -> {:reply, {:ok, category}, state}
      _ -> {:reply, :miss, Map.delete(state, id)}
    end
  end

  def handle_call({:put, id, category}, _from, state) do
    now = System.monotonic_time(:second)
    state = Map.reject(state, fn {_id, {_category, expires}} -> expires <= now end)
    state = if map_size(state) >= @limit, do: %{}, else: state
    {:reply, :ok, Map.put(state, id, {category, now + @ttl})}
  end
end
