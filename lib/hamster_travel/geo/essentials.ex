defmodule HamsterTravel.Geo.Essentials do
  @moduledoc """
  Reviewed travel facts. The station and source identifiers in the snapshot
  are also used by scripts/check-essentials.py. See docs/atlas-maintenance.md.
  """

  alias HamsterTravel.Geo.{TouristVisas, TravelAdvice}

  path = Path.expand("../../../priv/atlas/essentials.json", __DIR__)
  @external_resource path
  @entries path |> File.read!() |> Jason.decode!()
  @eu ~w(AT BE BG HR CY CZ DK EE FI FR DE GR HU IE IT LV LT LU MT NL PL PT RO SK SI ES SE)
  @budget_reviewed ~D[2026-12-30]
  @budgets %{
    "JP" => {Money.new!(:JPY, 21_750), "japan"},
    "AT" => {Money.new!(:EUR, 176), "austria"},
    "PL" => {Money.new!(:PLN, 295), "poland"}
  }
  @fcdo %{
    "BQ" => "bonaire-sint-eustatius-saba",
    "CA" => "canada",
    "EH" => "western-sahara",
    "FO" => "denmark",
    "GS" => "south-georgia-and-south-sandwich-islands",
    "IO" => "british-indian-ocean-territory",
    "PN" => "pitcairn-island",
    "SH" => "st-helena-ascension-and-tristan-da-cunha",
    "WF" => "wallis-and-futuna"
  }
  @services %{
    "AU" => {"000", "australia"},
    "CA" => {"911", "canada"},
    "CH" => {"112", "switzerland"},
    "NZ" => {"111", "new-zealand"},
    "US" => {"911", "usa"}
  }

  @spec for_country(String.t(), Date.t()) :: map()
  def for_country(iso, today) do
    data = Map.get(@entries, iso, %{})

    %{
      slug: data["advice"],
      advisory: TravelAdvice.for_destination(data["advice"], today),
      advice_link: advice_link(iso, data["advice"]),
      climate: climate(data["climate"]),
      power: data["power"],
      visas: TouristVisas.for_country(iso, today),
      emergency: emergency(iso),
      budget: if(Date.diff(today, @budget_reviewed) in 0..90, do: @budgets[iso]),
      budget_reviewed: @budget_reviewed
    }
  end

  defp advice_link(_iso, slug) when is_binary(slug),
    do: "https://travel.gc.ca/destinations/" <> slug

  defp advice_link(iso, _) when is_map_key(@fcdo, iso),
    do: "https://www.gov.uk/foreign-travel-advice/" <> @fcdo[iso]

  defp advice_link(_, _), do: "https://www.gov.uk/foreign-travel-advice"

  defp climate(nil), do: nil

  defp climate(%{"temp" => temperatures, "precip" => precipitation, "place" => place}) do
    months = Enum.zip(temperatures, precipitation) |> Enum.with_index(1)
    mild = Enum.filter(months, fn {{temp, _}, _} -> temp >= 12 and temp <= 23 end)

    picks =
      if(mild == [], do: months, else: mild)
      |> Enum.sort_by(fn {{_, mm}, _} -> mm end)
      |> Enum.take(3)
      |> Enum.map(&elem(&1, 1))
      |> Enum.sort()

    %{place: place, months: months, mild?: mild != [], picks: picks}
  end

  defp emergency(iso) when iso in @eu,
    do: {"112", "https://digital-strategy.ec.europa.eu/en/policies/112"}

  defp emergency("GB"),
    do:
      {"999 · 112", "https://www.gov.uk/guidance/999-and-112-the-uks-national-emergency-numbers"}

  defp emergency("JP"), do: {:japan, help("japan")}

  defp emergency(iso) do
    if service = @services[iso] do
      {number, slug} = service
      {number, help(slug)}
    end
  end

  defp help(slug), do: "https://www.gov.uk/foreign-travel-advice/#{slug}/getting-help"
end
