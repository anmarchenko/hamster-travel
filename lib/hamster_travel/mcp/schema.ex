defmodule HamsterTravel.Mcp.Schema do
  @moduledoc "Shared MCP JSON schemas and validation of the deliberately small schema vocabulary used by our tools."

  @spec object(map(), [String.t()]) :: map()
  def object(properties, required \\ []) do
    %{
      "type" => "object",
      "properties" => properties,
      "required" => required,
      "additionalProperties" => false
    }
  end

  @spec string(pos_integer()) :: map()
  def string(max \\ 8_000), do: %{"type" => "string", "maxLength" => max}

  @spec integer(integer(), integer()) :: map()
  def integer(min \\ 0, max \\ 2_147_483_647),
    do: %{"type" => "integer", "minimum" => min, "maximum" => max}

  @spec number(number(), number()) :: map()
  def number(min, max), do: %{"type" => "number", "minimum" => min, "maximum" => max}

  @spec nullable(map()) :: map()
  def nullable(schema), do: %{"anyOf" => [schema, %{"type" => "null"}]}

  @spec enum([term()]) :: map()
  def enum(values), do: %{"enum" => values}

  @spec array(map(), pos_integer(), non_neg_integer()) :: map()
  def array(items, max \\ 100, min \\ 0) do
    %{"type" => "array", "items" => items, "minItems" => min, "maxItems" => max}
  end

  @spec validate(term(), map()) :: :ok | {:error, map()}
  def validate(value, schema), do: check(value, schema, "arguments")

  defp check(value, %{"anyOf" => choices}, path) do
    case matching_variant(value, choices) do
      nil ->
        if Enum.any?(choices, &(check(value, &1, path) == :ok)),
          do: :ok,
          else: invalid(path, "does not match an allowed value")

      choice ->
        check(value, choice, path)
    end
  end

  defp check(value, %{"enum" => values}, path) do
    if value in values, do: :ok, else: invalid(path, "must be one of #{inspect(values)}")
  end

  defp check(value, %{"type" => "object"} = schema, path) when is_map(value) do
    properties = schema["properties"]
    missing = Enum.reject(schema["required"], &Map.has_key?(value, &1))
    unknown = Map.keys(value) -- Map.keys(properties)

    cond do
      missing != [] -> invalid(path, "missing fields: #{Enum.join(missing, ", ")}")
      unknown != [] -> invalid(path, "unknown fields: #{Enum.join(unknown, ", ")}")
      true -> check_fields(value, properties, path)
    end
  end

  defp check(value, %{"type" => "array"} = schema, path) when is_list(value) do
    if length(value) in schema["minItems"]..schema["maxItems"] do
      value
      |> Enum.with_index()
      |> Enum.reduce_while(:ok, fn {item, index}, :ok ->
        continue(check(item, schema["items"], "#{path}[#{index}]"))
      end)
    else
      invalid(path, "invalid list length")
    end
  end

  defp check(value, %{"type" => "string"} = schema, path) when is_binary(value) do
    if String.length(value) <= schema["maxLength"], do: :ok, else: invalid(path, "text too long")
  end

  defp check(value, %{"type" => "integer"} = schema, path) when is_integer(value) do
    if value in schema["minimum"]..schema["maximum"], do: :ok, else: invalid(path, "out of range")
  end

  defp check(value, %{"type" => "number"} = schema, path) when is_number(value) do
    if value >= schema["minimum"] && value <= schema["maximum"],
      do: :ok,
      else: invalid(path, "out of range")
  end

  defp check(nil, %{"type" => "null"}, _path), do: :ok
  defp check(value, %{"type" => "boolean"}, _path) when is_boolean(value), do: :ok
  defp check(_value, _schema, path), do: invalid(path, "wrong value type")

  defp matching_variant(%{"type" => type}, choices),
    do: Enum.find(choices, &(type in (get_in(&1, ["properties", "type", "enum"]) || [])))

  defp matching_variant(_value, _choices), do: nil

  defp check_fields(value, properties, path) do
    Enum.reduce_while(value, :ok, fn {key, item}, :ok ->
      continue(check(item, properties[key], path <> "." <> key))
    end)
  end

  defp continue(:ok), do: {:cont, :ok}
  defp continue(error), do: {:halt, error}

  defp invalid(path, message),
    do: {:error, %{code: "invalid_arguments", path: path, message: message}}
end
