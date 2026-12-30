defmodule AtlasReview do
  @moduledoc """
  Classify atlas comparisons without changing the displayed facts. Decisions
  apply to the exact source, country, field and both values that were reviewed.
  """

  @decisions Path.join(__DIR__, "atlas-decisions.jsonl")
  @statuses ~w(new changed unresolved known cosmetic)
  @actionable ~w(new changed unresolved)

  defp decisions do
    @decisions
    |> read_rows()
    |> Enum.map(fn
      [iso, field, local, upstream, source, status, reason]
      when status in ["known", "unresolved"] and is_binary(reason) and reason != "" ->
        {[iso, field, local, upstream, source], {status, reason}}
    end)
    |> Map.new()
  end

  defp read_rows(path) do
    rows = path |> File.stream!() |> Enum.map(&Jason.decode!/1)

    if length(Enum.uniq_by(rows, &key/1)) != length(rows),
      do: raise("Duplicate country, field and source in #{path}")

    rows
  end

  defp key([iso, field, _, _, source | _])
       when is_binary(iso) and is_binary(field) and is_binary(source),
       do: {iso, field, source}

  def previous(path) do
    path = if File.regular?(path <> ".all.jsonl"), do: path <> ".all.jsonl", else: path

    path
    |> read_rows()
    |> Enum.map(fn
      [_, _, _, _, _] = legacy -> legacy
      [_, _, _, _, _, status, _] = row when status in @statuses -> Enum.take(row, 5)
    end)
  end

  def review(rows, previous \\ nil) do
    decisions = decisions()
    prior = Map.new(previous || Map.keys(decisions), &{key(&1), &1})
    current = Map.new(rows, &{key(&1), &1})
    if map_size(current) != length(rows), do: raise("Duplicate atlas comparison")

    all =
      for row <- Enum.sort(rows) do
        {status, reason} = classify(row, Map.get(decisions, row), prior[key(row)])
        row ++ [status, reason]
      end

    cleared =
      for {id, old} <- prior, !Map.has_key?(current, id), !cosmetic?(old) do
        old ++ ["cleared", "Previous difference disappeared. Check which value changed."]
      end

    action = Enum.filter(all, &(Enum.at(&1, 5) in @actionable))
    %{all: all, action: Enum.sort(action ++ cleared)}
  end

  defp classify(_row, {status, reason}, _prior), do: {status, reason}

  defp classify(row, nil, prior) do
    cond do
      prior != nil and prior != row -> {"changed", "Local or upstream value changed"}
      cosmetic?(row) -> {"cosmetic", "Name formatting or diacritics"}
      prior == row -> {"unresolved", "Still requires verification"}
      true -> {"new", "First observation"}
    end
  end

  # Match only name fields. Keep scripts, word boundaries and capital counts intact.
  defp cosmetic?([_, "capital", capitals, name, "GeoNames"]),
    do: Enum.any?(capitals, &(spelling(&1) == spelling(name)))

  defp cosmetic?([_, "capitals", local, upstream, "REST Countries"]),
    do: Enum.sort(Enum.map(local, &spelling/1)) == Enum.sort(Enum.map(upstream, &spelling/1))

  defp cosmetic?([_, "native", local, upstream, "Annexare"]),
    do: spelling(local) == spelling(upstream)

  defp cosmetic?(_), do: false

  defp spelling(name) do
    name
    |> String.normalize(:nfd)
    |> String.downcase()
    |> String.replace(~r/(\p{Latin})\p{M}+/u, "\\1")
    |> String.replace(~r/[.'’ʻʼ]/u, "")
    |> String.replace(~r/[-\s]+/u, " ")
    |> String.trim()
  end

  def write(path, %{all: all, action: action}) do
    write_rows(path <> ".all.jsonl", all)
    write_rows(path, action)
    counts = Enum.frequencies_by(all, &Enum.at(&1, 5))
    counts = Map.put(counts, "cleared", Enum.count(action, &(Enum.at(&1, 5) == "cleared")))
    summary = Enum.map_join(@statuses ++ ["cleared"], ", ", &"#{Map.get(counts, &1, 0)} #{&1}")
    IO.puts("Atlas audit: #{summary}")
    IO.puts("Wrote #{length(action)} rows for review to #{path}")
  end

  defp write_rows(path, rows) do
    File.write!(path, Enum.map(rows, &[Jason.encode!(&1), "\n"]), [:exclusive])
  end
end
