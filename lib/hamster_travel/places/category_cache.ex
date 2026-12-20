defmodule HamsterTravel.Places.CategoryCache do
  @moduledoc false
  use GenServer

  @ttl 3_600
  @limit 2_000

  @type classification :: %{
          required(:category) => String.t() | nil,
          required(:airport_codes) => [String.t()],
          optional(:aliases) => [String.t()]
        }

  def start_link(_options), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @spec get(String.t()) :: {:ok, classification()} | :miss
  def get(id) do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, {:get, id}), else: :miss
  end

  @spec put(String.t(), classification()) :: :ok
  def put(id, classification) do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, {:put, id, classification})
    :ok
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:get, id}, _from, state) do
    now = System.monotonic_time(:second)

    case Map.get(state, id) do
      {%{category: _, airport_codes: _} = classification, expires} when expires > now ->
        {:reply, {:ok, classification}, state}

      _ ->
        {:reply, :miss, Map.delete(state, id)}
    end
  end

  def handle_call({:put, id, classification}, _from, state) do
    now = System.monotonic_time(:second)
    state = Map.reject(state, fn {_id, {_category, expires}} -> expires <= now end)
    state = if map_size(state) >= @limit, do: %{}, else: state
    {:reply, :ok, Map.put(state, id, {classification, now + @ttl})}
  end
end
