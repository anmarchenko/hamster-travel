defmodule HamsterTravelWeb.Planning.BudgetExpenseSheetTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Planning.{BudgetCategory, Expense, Trip}
  alias HamsterTravelWeb.Planning.BudgetExpenseSheet

  test "retains ISO currency precision in the copied expense amount" do
    category = %BudgetCategory{
      trip: %Trip{currency: "HUF"},
      actual_expenses: [%Expense{id: 1, price: Money.new(:HUF, "50.254")}]
    }

    assert %{expenses: [%{copy: "50.25"}]} = BudgetExpenseSheet.snapshot(category, "HUF", true)
  end
end
