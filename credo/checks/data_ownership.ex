defmodule HamsterTravelChecks.DataOwnership do
  use Credo.Check,
    category: :design,
    base_priority: :high,
    explanations: [
      check: """
      Build queries and persist schemas only in their owning context. Pass data
      between contexts through public APIs. This complements Boundary's module
      checks by detecting static schema references and local bindings. Dynamic
      runtime data flow requires manual review. Raw SQL and string table sources bypass schema ownership
      and are prohibited in domain contexts.
      """
    ]

  @query_functions ~w(from join where select order_by group_by having distinct limit offset lock preload)a
  @repo_functions ~w(all one one! get get! get_by get_by! exists? aggregate insert insert! insert_all
    update update! update_all insert_or_update insert_or_update! delete delete! delete_all preload reload reload!)a
  @multi_functions ~w(insert update insert_or_update delete insert_all update_all delete_all)a
  @contexts ~w(Accounts Geo Mcp Packing Planning Social)

  @impl true
  def run(%SourceFile{} = source_file, params) do
    if String.starts_with?(source_file.filename, "lib/hamster_travel/") do
      state = %{
        ctx: Context.build(source_file, params, __MODULE__),
        aliases: %{},
        bindings: %{},
        owner: nil,
        module: nil
      }

      {issues, _state} = scan(SourceFile.ast(source_file), state)
      Enum.uniq_by(issues, &{&1.line_no, &1.message})
    else
      []
    end
  end

  defp scan({:defmodule, _, [name, [do: body]]}, state) do
    module = resolve(name, state)
    owner = owner(module)
    {issues, _} = scan(body, %{state | owner: owner, module: module, bindings: %{}})
    {issues, state}
  end

  defp scan({:alias, _, [{{:., _, [prefix, :{}]}, _, names}]}, state) do
    aliases =
      Enum.reduce(names, state.aliases, fn {:__aliases__, _, parts}, aliases ->
        module = Module.concat([resolve(prefix, state) | parts])
        Map.put(aliases, List.last(parts), module)
      end)

    {[], %{state | aliases: aliases}}
  end

  defp scan({:alias, _, [name | opts]}, state) do
    module = resolve(name, state)

    alias_name =
      case opts do
        [[as: {:__aliases__, _, parts}]] -> List.last(parts)
        _ -> module |> Module.split() |> List.last() |> String.to_atom()
      end

    {[], put_in(state.aliases[alias_name], module)}
  end

  defp scan({kind, _, [head, body]}, state) when kind in [:def, :defp, :defmacro, :defmacrop] do
    local = bind_patterns(head, %{state | bindings: %{}})
    {issues, _} = scan(body, local)
    {issues, state}
  end

  defp scan({:=, _, [left, right]}, state) do
    {issues, state} = scan(right, state)
    models = models(right, state)
    {issues, bind(left, models, state)}
  end

  defp scan({:|>, _, [left, {function, meta, args}]}, state) when is_list(args),
    do: scan({function, meta, [left | args]}, state)

  defp scan({{:., _, [target, function]}, meta, args}, state) when is_list(args) do
    module = resolve(target, state)
    issues = operation_issues(module, function, args, meta, state)
    {nested, state} = scan(args, state)
    {issues ++ nested, state}
  end

  defp scan({function, meta, args}, state) when function in @query_functions and is_list(args) do
    issues = ownership_issues(args, meta, state) ++ table_issues(args, meta, state)
    {nested, state} = scan(args, state)
    {issues ++ nested, state}
  end

  defp scan({_, _, args}, state) when is_list(args), do: scan(args, state)
  defp scan({left, right}, state), do: scan([left, right], state)

  defp scan(nodes, state) when is_list(nodes) do
    Enum.reduce(nodes, {[], state}, fn node, {issues, state} ->
      {new, state} = scan(node, state)
      {issues ++ new, state}
    end)
  end

  defp scan(_, state), do: {[], state}

  defp operation_issues(module, function, args, meta, state) do
    case operation(module, function) do
      :sql when state.owner in @contexts ->
        [
          issue(
            "Raw SQL bypasses context data ownership; use an owning context API.",
            meta,
            state
          )
        ]

      :repo ->
        ownership_issues(args, meta, state) ++ table_issues([List.first(args)], meta, state)

      :query ->
        ownership_issues(args, meta, state) ++ table_issues(args, meta, state)

      :multi ->
        ownership_issues(args, meta, state)

      _ ->
        []
    end
  end

  defp operation(Ecto.Adapters.SQL, _function), do: :sql
  defp operation(HamsterTravel.Repo, function) when function in [:query, :query!], do: :sql
  defp operation(HamsterTravel.Repo, function) when function in @repo_functions, do: :repo
  defp operation(Ecto.Query, function) when function in @query_functions, do: :query
  defp operation(Ecto.Multi, function) when function in @multi_functions, do: :multi
  defp operation(_, _), do: nil

  defp ownership_issues(args, meta, state) do
    if state.owner in @contexts do
      for module <- models(args, state), owner(module) != state.owner do
        issue(
          "#{inspect(module)} data belongs to #{owner(module)}; call HamsterTravel.#{owner(module)} instead.",
          meta,
          state
        )
      end
    else
      []
    end
  end

  defp table_issues(args, meta, state) do
    {_, raw?} =
      Macro.prewalk(args, is_binary(List.first(args)), fn
        {:in, _, [_, table]} = node, raw? -> {node, raw? or is_binary(table)}
        node, raw? -> {node, raw?}
      end)

    if raw? and state.owner in @contexts do
      [
        issue(
          "String table sources bypass context data ownership; use an owning context schema.",
          meta,
          state
        )
      ]
    else
      []
    end
  end

  defp issue(message, meta, state),
    do: format_issue(state.ctx, message: message, line_no: meta[:line], trigger: "data ownership")

  defp models(ast, state) do
    {_, models} =
      Macro.prewalk(ast, MapSet.new(), fn
        {:^, _, _}, models ->
          {nil, models}

        {{:., _, [target, _function]}, _, args} = node, models when is_list(args) ->
          module = resolve(target, state)

          if schema?(module) or module in [Ecto.Changeset, Ecto.Query, HamsterTravel.Repo] do
            {node, models}
          else
            {nil, models}
          end

        {:__aliases__, _, _} = node, models ->
          module = resolve(node, state)
          models = if schema?(module), do: MapSet.put(models, module), else: models
          {node, models}

        {name, _, context} = node, models when is_atom(name) and is_atom(context) ->
          {node, MapSet.union(models, Map.get(state.bindings, name, MapSet.new()))}

        node, models ->
          {node, models}
      end)

    models
  end

  defp bind({name, _, context}, models, state) when is_atom(name) and is_atom(context),
    do: put_in(state.bindings[name], models)

  defp bind(_, _, state), do: state

  defp bind_patterns(ast, state) do
    {_, state} =
      Macro.prewalk(ast, state, fn
        {:=, _, [left, right]} = node, state ->
          {node, state |> bind_pattern(left, right) |> bind_pattern(right, left)}

        node, state ->
          {node, state}
      end)

    state
  end

  defp bind_pattern(state, {:%, _, [module, _]}, variable),
    do: bind(variable, models(module, state), state)

  defp bind_pattern(state, _, _), do: state

  defp resolve({:__aliases__, _, [first | rest]}, state),
    do: Module.concat([Map.get(state.aliases, first, first) | rest])

  defp resolve({:__MODULE__, _, _}, state), do: state.module
  defp resolve(module, _) when is_atom(module), do: module
  defp resolve(_, _), do: nil

  defp schema?(module),
    do:
      owner(module) in @contexts and Code.ensure_loaded?(module) and
        function_exported?(module, :__schema__, 1)

  defp owner(module) when is_atom(module) do
    case module |> Atom.to_string() |> String.split(".") do
      ["Elixir", "HamsterTravel", context | _] -> context
      _ -> nil
    end
  end
end
