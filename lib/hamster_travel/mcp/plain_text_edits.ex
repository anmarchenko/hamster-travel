defmodule HamsterTravel.Mcp.PlainTextEdits do
  @moduledoc false

  @spec apply(String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | {:error, String.t(), String.t()}
  def apply(text, "", replacement) do
    {:ok, Enum.join(Enum.reject([text, replacement], &(&1 == "")), "\n\n")}
  end

  def apply(text, find, replacement) do
    with {offset, length} <- :binary.match(text, find),
         scope = {offset + 1, byte_size(text) - offset - 1},
         :nomatch <- :binary.match(text, find, scope: scope) do
      {:ok,
       binary_part(text, 0, offset) <>
         replacement <>
         binary_part(text, offset + length, byte_size(text) - offset - length)}
    else
      _ ->
        {:error, "text_edit_conflict",
         "Find must match one exact excerpt of the latest full description"}
    end
  end
end
