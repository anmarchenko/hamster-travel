defmodule HamsterTravel.Planning.MoneyType do
  @moduledoc false

  use Ecto.ParameterizedType

  alias Money.Ecto.Composite.Type, as: CompositeType

  @impl true
  defdelegate init(opts), to: CompositeType

  @impl true
  defdelegate type(params), to: CompositeType

  @impl true
  defdelegate cast(value, params), to: CompositeType

  @impl true
  defdelegate load(value, loader, params), to: CompositeType

  @impl true
  defdelegate dump(value, dumper, params), to: CompositeType

  @impl true
  defdelegate embed_as(format, params), to: CompositeType

  # Ecto compares unset fields with cast values, including nil.
  @impl true
  def equal?(nil, nil, _params), do: true

  def equal?(%Money{} = left, %Money{} = right, params),
    do: CompositeType.equal?(left, right, params)

  def equal?(_left, _right, _params), do: false
end
