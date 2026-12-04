defmodule HamsterTravel.Planning.PubSubTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Planning.PubSub

  setup do
    trip_id = Ecto.UUID.generate()
    Phoenix.PubSub.subscribe(HamsterTravel.PubSub, "planning:#{trip_id}")
    %{trip_id: trip_id}
  end

  test "nested suppression restores normal broadcasts after the outer batch", %{trip_id: trip_id} do
    result = {:ok, %{id: 1}}

    assert :finished =
             PubSub.without_broadcasts(fn ->
               assert PubSub.broadcast(result, [:activity, :created], trip_id) == result

               PubSub.without_broadcasts(fn ->
                 PubSub.broadcast(result, [:activity, :updated], trip_id)
               end)

               PubSub.broadcast(result, [:activity, :deleted], trip_id)
               :finished
             end)

    refute_received {_, _}
    assert PubSub.broadcast(result, [:activity, :created], trip_id) == result
    assert_receive {[:activity, :created], %{value: %{id: 1}}}
  end

  test "exceptions restore normal broadcasts without emitting suppressed events", %{
    trip_id: trip_id
  } do
    assert_raise RuntimeError, "batch failed", fn ->
      PubSub.without_broadcasts(fn ->
        PubSub.broadcast({:ok, %{id: 1}}, [:activity, :created], trip_id)
        raise "batch failed"
      end)
    end

    refute_received {_, _}
    PubSub.broadcast({:ok, %{id: 2}}, [:activity, :created], trip_id)
    assert_receive {[:activity, :created], %{value: %{id: 2}}}
  end
end
