defmodule HamsterTravel.Planning.PubSub do
  @moduledoc false

  @topic "planning"

  def broadcast({:ok, result} = return_tuple, event, trip_id) do
    unless Process.get({__MODULE__, :suppress}, false) do
      Phoenix.PubSub.broadcast(
        HamsterTravel.PubSub,
        @topic <> ":#{trip_id}",
        {event, %{value: result}}
      )
    end

    return_tuple
  end

  def broadcast({:error, _reason} = result, _, _), do: result

  @doc "Suppress planning notifications in the current process for the duration of a batch."
  @spec without_broadcasts((-> term())) :: term()
  def without_broadcasts(fun) do
    key = {__MODULE__, :suppress}
    previous = Process.put(key, true)

    try do
      fun.()
    after
      if is_nil(previous), do: Process.delete(key), else: Process.put(key, previous)
    end
  end
end
