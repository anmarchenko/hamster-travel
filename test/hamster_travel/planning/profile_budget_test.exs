defmodule HamsterTravel.Planning.ProfileBudgetTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Planning.{Expense, ProfileBudget, Trip}

  test "ranks the top five totals and daily costs after conversion, with stable ties" do
    trips = [
      trip("a", 100, 1),
      %{trip("b", 0, 2) | expenses: [expense(220, :USD)]},
      trip("c", 300, 10),
      trip("d", 400, 4),
      trip("e", 500, 2),
      trip("f", 600, 20),
      %{trip("g", 0, 7) | expenses: [expense(750), expense(-50)]}
    ]

    report = ProfileBudget.build(Enum.reverse(trips), "EUR")

    assert ids(report.rankings.most_expensive) == ["g", "f", "e", "d", "c"]
    assert ids(report.rankings.most_expensive_per_day) == ["e", "a", "b", "d", "g"]
    assert Money.equal?(report.total, Money.new(:EUR, 2800))
    assert Money.equal?(hd(report.rankings.most_expensive_per_day).per_day, Money.new(:EUR, 250))
    assert report.excluded_trips == 0
  end

  test "does not double count category actuals and preserves partial totals without ranking them" do
    reconciled = %{
      trip("reconciled", 0, 2)
      | expenses: [
          %{expense(100) | budget_role: "category_estimate"},
          %{expense(1000) | budget_role: "category_actual"}
        ]
    }

    partial = %{trip("partial", 0, 2) | expenses: [expense(20), expense(500, :JPY)]}
    report = ProfileBudget.build([reconciled, partial], :EUR)

    assert ids(report.rankings.most_expensive) == ["reconciled"]
    assert Money.equal?(report.total, Money.new(:EUR, 120))
    assert report.unavailable_expenses == 1
    assert report.excluded_trips == 1
  end

  test "excludes missing and nonpositive budgets and invalid durations from every ranking" do
    trips = [
      %{trip("empty", 0, 2) | expenses: []},
      trip("zero", 0, 2),
      trip("refund", -10, 2),
      trip("zero_days", 100, 0),
      trip("unknown_days", 200, nil)
    ]

    report = ProfileBudget.build(trips, :EUR)

    assert Enum.all?(report.rankings, fn {_key, entries} -> entries == [] end)
    assert Money.equal?(report.total, Money.new(:EUR, 290))
    assert report.excluded_trips == 5
  end

  test "handles empty history and unavailable conversions without claiming zero spending" do
    assert Money.equal?(ProfileBudget.build([], :EUR).total, Money.new(:EUR, 0))
    trip = %{trip("unavailable", 0, 2) | expenses: [expense(0), expense(500, :JPY)]}
    report = ProfileBudget.build([trip], :EUR)

    assert report.total == nil
    assert report.unavailable_expenses == 1
    assert report.rankings.most_expensive == []
  end

  test "yearly spending includes refunds and partial totals, and uses the start year" do
    trips = [
      %{trip("cross_year", 100, 3) | start_date: ~D[2023-12-31], end_date: ~D[2024-01-02]},
      %{trip("missing", 0, 2) | start_date: ~D[2024-01-01], expenses: [expense(500, :JPY)]},
      %{trip("converted", 0, 2) | start_date: ~D[2025-01-01], expenses: [expense(220, :USD)]},
      %{
        trip("partial", 0, 2)
        | start_date: ~D[2025-02-01],
          expenses: [expense(40), expense(500, :JPY)]
      },
      %{trip("refund", -10, 2) | start_date: ~D[2025-03-01]}
    ]

    report = ProfileBudget.build(trips, :EUR)
    [first, missing, last] = report.yearly_spending

    assert [first.year, missing.year, last.year] == [2023, 2024, 2025]
    assert Money.equal?(first.total, Money.new(:EUR, 100))
    assert missing.total == nil
    assert missing.unavailable_expenses == 1
    assert missing.trips == []
    assert Money.equal?(last.total, Money.new(:EUR, 230))
    assert last.unavailable_expenses == 1
    assert Enum.map(last.trips, & &1.id) == ["converted", "partial", "refund"]
    assert Money.equal?(List.last(last.trips).total, Money.new(:EUR, -10))
    assert Money.equal?(report.total, Money.add!(first.total, last.total))
  end

  defp trip(id, amount, duration) do
    %Trip{
      id: id,
      name: "Trip #{id}",
      slug: "trip-#{id}",
      start_date: ~D[2026-01-01],
      duration: duration,
      expenses: [expense(amount)]
    }
  end

  defp expense(amount, currency \\ :EUR), do: %Expense{price: Money.new(currency, amount)}

  defp ids(entries), do: Enum.map(entries, & &1.id)
end
