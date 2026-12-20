defmodule HamsterTravel.Places.GeoapifyRequestLimiter do
  @moduledoc "Geoapify request pacing and budget configuration."

  alias HamsterTravel.Utilities.RequestLimiter

  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(options) do
    %{id: __MODULE__, start: {__MODULE__, :start_link, [options]}}
  end

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(_options) do
    :hamster_travel
    |> Application.fetch_env!(:places)
    |> Keyword.take([:requests_per_second, :daily_budget])
    |> Keyword.put(:name, __MODULE__)
    |> RequestLimiter.start_link()
  end

  @spec acquire() :: boolean()
  def acquire, do: RequestLimiter.acquire(__MODULE__)
end
