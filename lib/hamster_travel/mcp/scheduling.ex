defmodule HamsterTravel.Mcp.Scheduling do
  @moduledoc false

  alias HamsterTravel.Planning.{Accommodation, Transfer}

  @spec item_attrs(String.t(), map(), struct() | nil) :: {:ok, map()} | {:error, map()}
  def item_attrs("accommodation", attrs, existing) do
    first = Map.get(attrs, "start_day", existing && existing.start_day)
    checkout = Map.get(attrs, "end_day", existing && existing.end_day + 1)

    if is_integer(first) && is_integer(checkout) && checkout <= first do
      invalid("end_day", "Checkout day must be after check-in day")
    else
      {:ok,
       if(Map.has_key?(attrs, "end_day"),
         do: Map.update!(attrs, "end_day", &(&1 - 1)),
         else: attrs
       )}
    end
  end

  def item_attrs("transfer", attrs, _existing) do
    Enum.reduce_while(~w(departure arrival), {:ok, attrs}, fn endpoint, {:ok, attrs} ->
      field = endpoint <> "_time"

      case Map.fetch(attrs, field) do
        :error ->
          {:cont, {:ok, attrs}}

        {:ok, value} ->
          case Time.from_iso8601(value <> ":00") do
            {:ok, _time} when byte_size(value) == 5 ->
              {:cont, {:ok, attrs}}

            _ ->
              {:halt, invalid(field, "Supply a local time in HH:MM format")}
          end
      end
    end)
  end

  def item_attrs(_type, attrs, _existing), do: {:ok, attrs}

  @spec for_mcp(map(), struct()) :: map()
  def for_mcp(result, %Accommodation{end_day: last}), do: Map.put(result, :end_day, last + 1)

  def for_mcp(result, %Transfer{} = transfer) do
    result
    |> Map.put(:departure_time, Calendar.strftime(transfer.departure_time, "%H:%M"))
    |> Map.put(:arrival_time, Calendar.strftime(transfer.arrival_time, "%H:%M"))
  end

  def for_mcp(result, _record), do: result

  defp invalid(path, message),
    do: {:error, %{code: "invalid_arguments", path: path, message: message}}
end
