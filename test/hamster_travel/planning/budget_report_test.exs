defmodule HamsterTravel.Planning.BudgetReportTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Planning
  alias HamsterTravel.Planning.{Accommodation, Activity, BudgetCategory, Expense, Trip}

  test "includes category estimates without double counting actual entries and totals each tab" do
    trip =
      trip([
        expense(100, accommodation_id: 1),
        expense(50, transfer_id: 2),
        expense(25, activity_id: 3),
        expense(10, day_expense_id: 4),
        expense(200, budget_category_id: 5, budget_role: "category_estimate"),
        expense(30, budget_category_id: 5, budget_role: "category_actual"),
        expense(20, budget_category_id: 5, budget_role: "category_actual"),
        expense(0, activity_id: 6)
      ])

    report = Planning.budget_report(trip, "EUR")

    assert Money.equal?(report.total, Money.new(:EUR, 385))
    assert Money.equal?(report.daily_average, Money.new(:EUR, "192.50"))
    assert Money.equal?(report.itinerary_budget, Money.new(:EUR, 150))
    assert Money.equal?(report.activities_budget, Money.new(:EUR, 25))
    assert report.expense_count == 5
    assert Enum.map(report.largest, &Decimal.to_integer(&1.amount)) == [200, 100, 50, 25, 10]
    assert Enum.find(report.largest, &(&1.group == :activities)).name == "Museum"

    category = Enum.find(report.groups, &(&1.key == {:category, 5}))
    assert report.estimated?
    assert hd(report.largest).estimate?
    assert category.name == "Food"
    assert category.food?
    assert category.compare?
    refute Enum.find(report.groups, &(&1.key == :hotels)).compare?
    assert Money.equal?(category.budget, Money.new(:EUR, 200))
    assert Money.equal?(category.recorded, Money.new(:EUR, 50))
  end

  test "only unrecalculated categories show comparisons and groups sort by converted cost descending" do
    trip =
      trip([
        expense(100, accommodation_id: 1),
        %{expense(220, transfer_id: 2) | price: Money.new(:USD, 220)},
        expense(150, budget_category_id: 5, budget_role: "category_estimate"),
        expense(75, budget_category_id: 7, budget_role: "category_estimate"),
        expense(75, budget_category_id: 7, budget_role: "category_actual"),
        expense(50, budget_category_id: 8, budget_role: "category_estimate"),
        expense(20, activity_id: 3)
      ])

    trip = %{
      trip
      | budget_categories:
          trip.budget_categories ++
            [
              %BudgetCategory{id: 7, name: "Souvenirs", recalculated: true},
              %BudgetCategory{id: 8, name: "Shopping", recalculated: false}
            ]
    }

    report = Planning.budget_report(trip, :EUR)

    assert Enum.map(report.groups, & &1.key) == [
             :transfers,
             {:category, 5},
             :hotels,
             {:category, 7},
             {:category, 8},
             :activities
           ]

    assert Enum.map(report.groups, & &1.compare?) == [false, true, false, false, true, false]
  end

  test "converts before ranking, preserves refunds, and reports unavailable conversions" do
    trip = trip([expense(100), %{expense(220) | price: Money.new(:USD, 220)}, expense(-10)])
    trip = %{trip | expenses: trip.expenses ++ [%{expense(500) | price: Money.new(:JPY, 500)}]}
    report = Planning.budget_report(trip, :EUR)

    assert Money.equal?(report.total, Money.new(:EUR, 290))
    assert report.unavailable_count == 1
    assert report.expense_count == 3
    assert Decimal.equal?(hd(report.largest).amount, 200)
    assert hd(report.largest).price.currency == :USD
  end

  test "empty and zero-only trips have no ranked spending or division by zero" do
    for expenses <- [[], [expense(0)]] do
      report = Planning.budget_report(%{trip(expenses) | duration: 0}, :EUR)

      assert Money.equal?(report.total, Money.new(:EUR, 0))
      assert Money.equal?(report.daily_average, Money.new(:EUR, 0))
      assert report.expense_count == 0
      assert report.largest == []
      assert report.typical_hotel_night == nil
    end
  end

  test "typical hotel night weights converted prices by nights and excludes unpriced or unconvertible stays" do
    trip =
      trip([
        expense(200, accommodation_id: 1),
        %{expense(220, accommodation_id: 2) | price: Money.new(:USD, 220)},
        expense(0, accommodation_id: 3),
        %{expense(500, accommodation_id: 4) | price: Money.new(:JPY, 500)}
      ])

    trip = %{
      trip
      | accommodations: [
          %Accommodation{id: 1, start_day: 0, end_day: 1},
          %Accommodation{id: 2, start_day: 3, end_day: 3},
          %Accommodation{id: 3, start_day: 0, end_day: 20},
          %Accommodation{id: 4, start_day: 0, end_day: 5},
          %Accommodation{id: 5, start_day: 0, end_day: 8}
        ]
    }

    report = Planning.budget_report(trip, :EUR)
    assert Money.equal?(Money.round(report.typical_hotel_night), Money.new(:EUR, "133.33"))
  end

  test "finished trips suppress matching plans at currency precision without hiding real differences" do
    for {currency, estimate, actual, compare?} <- [
          {:EUR, "50", "50", false},
          {:EUR, "50.001", "50", false},
          {:EUR, "55", "50", true},
          {:HUF, "50.25", "50", true}
        ] do
      trip =
        trip([
          %Expense{
            price: Money.new(currency, estimate),
            budget_category_id: 5,
            budget_role: "category_estimate"
          },
          %Expense{
            price: Money.new(currency, actual),
            budget_category_id: 5,
            budget_role: "category_actual"
          }
        ])

      trip = %{trip | currency: Atom.to_string(currency)}

      assert hd(Planning.budget_report(%{trip | status: Trip.finished()}, currency).groups).compare? ==
               compare?

      assert hd(Planning.budget_report(%{trip | status: Trip.planned()}, currency).groups).compare?
    end
  end

  defp trip(expenses) do
    %Trip{
      currency: "EUR",
      duration: 2,
      expenses: expenses,
      accommodations: [],
      transfers: [],
      activities: [%Activity{id: 3, name: "Museum"}],
      day_expenses: [],
      budget_categories: [%BudgetCategory{id: 5, name: "Food", kind: "food"}]
    }
  end

  defp expense(amount, attrs \\ []) do
    struct!(%Expense{price: Money.new(:EUR, amount)}, attrs)
  end
end
