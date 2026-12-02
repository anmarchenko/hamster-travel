defmodule HamsterTravelChecks.ModulePlacement do
  use Credo.Check,
    category: :design,
    base_priority: :high,
    param_defaults: [contexts: [], infrastructure: []],
    explanations: [
      check: """
      Only registered context entry points and application infrastructure belong
      directly in lib/hamster_travel. Context internals belong in the matching
      context directory and namespace. Shared helpers belong in utilities/ under
      HamsterTravel.Utilities. Register new contexts explicitly in .credo.exs.
      """
    ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    case Path.split(source_file.filename) do
      ["lib", "hamster_travel" | _] ->
        ctx = Context.build(source_file, params, __MODULE__)
        result = Credo.Code.prewalk(source_file, &walk/2, ctx)
        result.issues

      _ ->
        []
    end
  end

  defp walk({:defmodule, meta, [{:__aliases__, _, [:HamsterTravel | names]} | _]} = ast, ctx) do
    if allowed_location?(names, Path.split(ctx.source_file.filename), ctx.params) do
      {ast, ctx}
    else
      name = Enum.join([:HamsterTravel | names], ".")

      issue =
        format_issue(ctx,
          message:
            "#{name} must use its context directory and namespace, or HamsterTravel.Utilities. " <>
              "Only registered contexts and infrastructure may live at the application root.",
          trigger: name,
          line_no: meta[:line]
        )

      {ast, put_issue(ctx, issue)}
    end
  end

  defp walk(ast, ctx), do: {ast, ctx}

  defp allowed_location?([name], ["lib", "hamster_travel", filename], params) do
    name = to_string(name)

    name in (params.contexts ++ params.infrastructure) and
      filename == Macro.underscore(name) <> ".ex"
  end

  defp allowed_location?([group, _ | _], ["lib", "hamster_travel", directory | _], params) do
    group = to_string(group)
    group in ["Utilities" | params.contexts] and directory == Macro.underscore(group)
  end

  defp allowed_location?(_names, _path, _params), do: false
end
