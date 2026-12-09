defmodule HamsterTravel.Planning.ProfileBudget do
  @moduledoc false

  alias HamsterTravel.Planning.{Expense, Trip}

  @type entry :: %{
          id: String.t(),
          name: String.t(),
          slug: String.t(),
          start_date: Date.t() | nil,
          duration: pos_integer(),
          cover: map() | String.t() | nil,
          total: Money.t(),
          per_day: Money.t()
        }
  @type rankings :: %{
          most_expensive: [entry()],
          most_expensive_per_day: [entry()]
        }
  @type spending_year :: %{
          year: integer(),
          total: Money.t() | nil,
          unavailable_expenses: non_neg_integer(),
          trips: [map()]
        }

  @spec build([Trip.t()], atom() | String.t(), pos_integer()) :: %{
          total: Money.t() | nil,
          unavailable_expenses: non_neg_integer(),
          excluded_trips: non_neg_integer(),
          yearly_spending: [spending_year()],
          rankings: rankings()
        }
  def build(trips, currency, limit \\ 5) do
    summaries = Enum.map(trips, &summarize(&1, currency))
    unavailable = Enum.sum(Enum.map(summaries, & &1.unavailable))
    available = Enum.sum(Enum.map(summaries, & &1.available))
    total = Enum.reduce(summaries, Money.new(currency, 0), &Money.add!(&1.total, &2))
    entries = Enum.filter(summaries, &rankable?/1)

    %{
      total: if(available == 0 && unavailable > 0, do: nil, else: total),
      unavailable_expenses: unavailable,
      excluded_trips: length(trips) - length(entries),
      yearly_spending: yearly_spending(summaries, currency),
      rankings: %{
        most_expensive: rank(entries, :total, limit),
        most_expensive_per_day: rank(entries, :per_day, limit)
      }
    }
  end

  defp yearly_spending(summaries, currency) do
    summaries
    |> Enum.reject(&is_nil(&1.start_date))
    |> Enum.group_by(& &1.start_date.year)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {year, trips} ->
      unavailable = Enum.sum(Enum.map(trips, & &1.unavailable))
      available = Enum.sum(Enum.map(trips, & &1.available))
      total = Enum.reduce(trips, Money.new(currency, 0), &Money.add!(&1.total, &2))

      %{
        year: year,
        total: if(available == 0 && unavailable > 0, do: nil, else: total),
        unavailable_expenses: unavailable,
        trips:
          trips
          |> Enum.filter(&(&1.available > 0))
          |> Enum.sort_by(&{Date.to_iso8601(&1.start_date), &1.id})
          |> Enum.map(&Map.take(&1, [:id, :name, :slug, :total, :unavailable]))
      }
    end)
  end

  defp summarize(trip, currency) do
    {total, available, unavailable} =
      trip.expenses
      |> Enum.reject(&(Expense.budget_role_actual?(&1) || Decimal.equal?(&1.price.amount, 0)))
      |> Enum.reduce({Money.new(currency, 0), 0, 0}, fn expense,
                                                        {total, available, unavailable} ->
        converted =
          if expense.price.currency == total.currency,
            do: {:ok, expense.price},
            else: Money.to_currency(expense.price, currency)

        case converted do
          {:ok, price} -> {Money.add!(total, price), available + 1, unavailable}
          {:error, _reason} -> {total, available, unavailable + 1}
        end
      end)

    %{
      id: trip.id,
      name: trip.name,
      slug: trip.slug,
      start_date: trip.start_date,
      duration: trip.duration,
      cover: trip.cover,
      total: total,
      per_day: daily_cost(total, trip.duration),
      available: available,
      unavailable: unavailable
    }
  end

  defp daily_cost(total, duration) when is_integer(duration) and duration > 0,
    do: Money.div!(total, duration)

  defp daily_cost(_total, _duration), do: nil

  defp rankable?(entry) do
    entry.unavailable == 0 && entry.available > 0 && entry.per_day != nil &&
      Decimal.positive?(entry.total.amount)
  end

  defp rank(entries, key, limit) do
    entries
    |> Enum.sort_by(&{&1.start_date && Date.to_iso8601(&1.start_date), &1.id})
    |> Enum.sort_by(&Map.fetch!(&1, key).amount, {:desc, Decimal})
    |> Enum.take(limit)
    |> Enum.map(&Map.drop(&1, [:available, :unavailable]))
  end
end
