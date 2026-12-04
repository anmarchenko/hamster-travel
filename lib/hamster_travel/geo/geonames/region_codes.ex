defmodule HamsterTravel.Geo.Geonames.RegionCodes do
  @moduledoc false

  import Ecto.Query

  alias HamsterTravel.Geo.{City, Region}
  alias HamsterTravel.Repo

  # Must run inside the country import transaction. GeoNames can reassign an
  # admin code to a different region, or change the code of an existing region.
  # Stage conflicting keys while retaining every region and its city links.
  @spec prepare([map()], String.t()) :: [map()]
  def prepare(incoming, country_code) do
    by_id = Map.new(incoming, &{&1.geonames_id, &1})
    by_code = Map.new(incoming, &{&1.region_code, &1.geonames_id})
    incoming_ids = Map.keys(by_id)

    Region
    |> where(
      [region],
      region.country_code == ^country_code or region.geonames_id in ^incoming_ids
    )
    |> Repo.all()
    |> Enum.filter(&changing_key?(&1, by_id, by_code, country_code))
    |> Enum.map(&stage/1)
  end

  @spec restore([map()]) :: :ok
  def restore(links) do
    Enum.each(links, fn %{region_id: region_id, city_ids: city_ids} ->
      region = Repo.get!(Region, region_id)

      City
      |> where([city], city.id in ^city_ids)
      |> Repo.update_all(
        set: [country_code: region.country_code, region_code: region.region_code]
      )
    end)
  end

  defp changing_key?(region, by_id, by_code, country_code) do
    case Map.get(by_id, region.geonames_id) do
      nil ->
        region.country_code == country_code and Map.has_key?(by_code, region.region_code)

      incoming ->
        {region.country_code, region.region_code} != {incoming.country_code, incoming.region_code}
    end
  end

  defp stage(region) do
    cities =
      from(city in City,
        where:
          city.country_code == ^region.country_code and city.region_code == ^region.region_code
      )

    city_ids = Repo.all(from(city in cities, select: city.id))
    Repo.update_all(cities, set: [region_code: nil])

    # A retired region keeps a unique internal code. Its ID, GeoNames identity,
    # and cities absent from the new dump remain available.
    Repo.update_all(from(row in Region, where: row.id == ^region.id),
      set: [region_code: "geonames:#{region.geonames_id}"]
    )

    %{region_id: region.id, city_ids: city_ids}
  end
end
