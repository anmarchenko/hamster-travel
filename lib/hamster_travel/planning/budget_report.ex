defmodule HamsterTravel.Planning.BudgetReport do
  @moduledoc false

  alias HamsterTravel.Geo
  alias HamsterTravel.Planning.{BudgetCategory, Expense, Expenses, Transfer, Trip}

  @doc """
  Summarizes a fully loaded trip using category totals and individual source costs.

  Category estimates contribute to the total and rankings. Actual category entries
  are used only for comparison, avoiding double counting. Finishing a trip already
  reconciles its category estimates with actuals through the category lifecycle.
  Unconvertible prices are excluded and counted explicitly.
  """
  @spec build(Trip.t(), atom() | String.t()) :: map()
  def build(%Trip{} = trip, currency) do
    expenses = trip.expenses
    rows = Enum.map(expenses, &expense_row(&1, trip, currency))
    available = Enum.reject(rows, &is_nil(&1.amount))
    budgeted = Enum.reject(available, &(&1.actual? || Decimal.equal?(&1.amount, 0)))
    total = sum(budgeted, currency)

    groups =
      available
      |> Enum.group_by(& &1.group)
      |> Enum.map(fn {group, entries} ->
        %{
          key: group,
          name: hd(entries).group_name,
          food?: hd(entries).food?,
          compare?: hd(entries).compare?,
          budget: entries |> Enum.reject(& &1.actual?) |> sum(currency),
          recorded: entries |> Enum.reject(& &1.estimate?) |> sum(currency)
        }
      end)
      |> Enum.map(&hide_matching_plan(&1, trip))
      |> Enum.sort_by(& &1.budget.amount, {:desc, Decimal})

    %{
      currency: total.currency,
      estimated?: trip.status != Trip.finished(),
      total: total,
      daily_average: Money.div!(total, max(trip.duration, 1)),
      typical_hotel_night: typical_hotel_night(available, currency),
      groups: groups,
      largest: budgeted |> Enum.sort_by(& &1.amount, {:desc, Decimal}) |> Enum.take(5),
      expense_count: length(budgeted),
      unavailable_count: Enum.count(rows, &is_nil(&1.amount)),
      itinerary_budget: tab_budget(trip, &(&1.accommodation_id || &1.transfer_id)),
      activities_budget: tab_budget(trip, & &1.activity_id)
    }
  end

  defp hide_matching_plan(group, %{status: "2_finished"}) do
    budget = Money.round(group.budget, currency_digits: :iso)
    recorded = Money.round(group.recorded, currency_digits: :iso)
    equal? = Money.equal?(budget, recorded)
    %{group | compare?: group.compare? && !equal?}
  end

  defp hide_matching_plan(group, _trip), do: group

  defp expense_row(expense, trip, currency) do
    {group, item, category} = source(expense, trip)

    %{
      id: expense.id,
      group: group,
      group_name: category && category.name,
      food?: category != nil && BudgetCategory.food?(category),
      compare?: category != nil && !category.recalculated,
      name: item_name(item) || expense.name,
      nights: stay_nights(item),
      price: expense.price,
      amount: converted_amount(expense.price, currency),
      estimate?: expense.budget_role == Expense.budget_role_estimate(),
      actual?: Expense.budget_role_actual?(expense)
    }
  end

  defp source(%{budget_category_id: id}, trip) when not is_nil(id) do
    category = Enum.find(trip.budget_categories, &(&1.id == id))
    {{:category, id}, category, category}
  end

  defp source(%{accommodation_id: id}, trip) when not is_nil(id),
    do: {:hotels, Enum.find(trip.accommodations, &(&1.id == id)), nil}

  defp source(%{transfer_id: id}, trip) when not is_nil(id),
    do: {:transfers, Enum.find(trip.transfers, &(&1.id == id)), nil}

  defp source(%{activity_id: id}, trip) when not is_nil(id),
    do: {:activities, Enum.find(trip.activities, &(&1.id == id)), nil}

  defp source(%{day_expense_id: id}, trip) when not is_nil(id),
    do: {:other, Enum.find(trip.day_expenses, &(&1.id == id)), nil}

  defp source(_expense, _trip), do: {:other, nil, nil}

  defp item_name(%Transfer{
         departure_city: %Geo.City{} = departure,
         arrival_city: %Geo.City{} = arrival
       }) do
    "#{Geo.city_name(departure)} → #{Geo.city_name(arrival)}"
  end

  defp item_name(%{name: name}), do: name
  defp item_name(_), do: nil

  defp stay_nights(%{start_day: first, end_day: last})
       when is_integer(first) and is_integer(last),
       do: max(last - first + 1, 0)

  defp stay_nights(_item), do: 0

  # Weight by stay length, using the same inclusive nights as accommodation cards.
  # Unpriced stays and unavailable conversions must not lower the average.
  defp typical_hotel_night(rows, currency) do
    hotels =
      Enum.filter(rows, &(&1.group == :hotels && &1.nights > 0 && !Decimal.equal?(&1.amount, 0)))

    nights = Enum.reduce(hotels, 0, &(&1.nights + &2))

    if nights > 0, do: hotels |> sum(currency) |> Money.div!(nights)
  end

  defp converted_amount(price, currency) do
    case Money.to_currency(price, currency) do
      {:ok, money} -> money.amount
      {:error, _reason} -> nil
    end
  end

  defp sum(rows, currency) do
    amount = Enum.reduce(rows, Decimal.new(0), &Decimal.add(&1.amount, &2))
    Money.new(currency, amount)
  end

  defp tab_budget(trip, filter) do
    expenses = Enum.filter(trip.expenses, filter)
    Expenses.calculate_budget(%{trip | expenses: expenses})
  end
end
