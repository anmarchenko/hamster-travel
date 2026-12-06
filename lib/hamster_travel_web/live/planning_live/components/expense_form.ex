defmodule HamsterTravelWeb.Planning.ExpenseForm do
  @moduledoc false

  # Preserve an unknown cost when an existing unpriced item is edited.
  @spec preserve_unknown_cost(map(), map() | nil) :: map()
  def preserve_unknown_cost(params, %{expense: nil}) do
    case params do
      %{"expense" => %{"price" => %{"amount" => amount}}} when amount in [nil, ""] ->
        Map.delete(params, "expense")

      _ ->
        params
    end
  end

  def preserve_unknown_cost(params, _item), do: params
end
