defmodule HamsterTravel.Geo.TravelAdvice do
  @moduledoc "Weekly Canadian advisory levels, verified with scripts/update_advisories.py."

  path = Path.expand("../../../priv/atlas/advisories.json", __DIR__)
  @external_resource path
  %{"checked" => checked, "reports" => reports} = path |> File.read!() |> Jason.decode!()
  @checked Date.from_iso8601!(checked)
  @reports reports

  @spec for_destination(String.t() | nil, Date.t()) :: map() | nil
  def for_destination(slug, today) do
    with true <- Date.diff(today, @checked) in 0..7,
         %{"level" => level, "regional" => regional}
         when level in ~w(normal caution avoid_nonessential avoid) and is_boolean(regional) <-
           @reports[slug] do
      %{level: level, regional?: regional, checked: @checked}
    else
      _ -> nil
    end
  end
end
