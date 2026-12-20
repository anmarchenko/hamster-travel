defmodule HamsterTravel.Utilities.RequestLimiterTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Utilities.RequestLimiter

  test "named use cases have independent limits and daily budgets" do
    first =
      start_supervised!(
        {RequestLimiter,
         name: :utility_test_first_limiter, requests_per_second: 1, daily_budget: 1}
      )

    second =
      start_supervised!(
        {RequestLimiter,
         name: :utility_test_second_limiter, requests_per_second: 2, daily_budget: 2}
      )

    assert RequestLimiter.acquire(:utility_test_first_limiter)
    refute RequestLimiter.acquire(first)
    assert RequestLimiter.acquire(:utility_test_second_limiter)
    assert RequestLimiter.acquire(second)
    refute RequestLimiter.acquire(second)
    refute RequestLimiter.acquire(first)
  end

  test "concurrent requests wait for slots within a rolling second and respect the daily budget" do
    {:ok, limiter} =
      start_supervised({RequestLimiter, name: nil, requests_per_second: 2, daily_budget: 6})

    tasks =
      for _ <- 1..6 do
        Task.async(fn ->
          assert RequestLimiter.acquire(limiter)
          System.monotonic_time(:millisecond)
        end)
      end

    times = tasks |> Task.await_many(5_000) |> Enum.sort()

    for {first, third} <- Enum.zip(times, Enum.drop(times, 2)) do
      assert third - first >= 990
    end

    refute RequestLimiter.acquire(limiter)
    refute RequestLimiter.allow?(limiter)
  end

  test "canceling a waiting request leaves its daily-budget slot available" do
    {:ok, limiter} =
      start_supervised({RequestLimiter, name: nil, requests_per_second: 1, daily_budget: 2})

    assert RequestLimiter.acquire(limiter)
    owner = self()

    waiter =
      Task.async(fn ->
        send(owner, :waiting)
        RequestLimiter.acquire(limiter)
      end)

    assert_receive :waiting
    assert Task.shutdown(waiter, :brutal_kill) == nil
    assert RequestLimiter.acquire(limiter)
    refute RequestLimiter.acquire(limiter)
  end

  test "global admission limits account for both query volume and a daily budget" do
    {:ok, limiter} =
      start_supervised({RequestLimiter, name: nil, requests_per_second: 2, daily_budget: 2})

    assert RequestLimiter.allow?(limiter)
    assert RequestLimiter.allow?(limiter)
    refute RequestLimiter.allow?(limiter)
  end
end
