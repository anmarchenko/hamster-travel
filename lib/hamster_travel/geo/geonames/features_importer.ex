defmodule HamsterTravel.Geo.Geonames.FeaturesImporter do
  import Ecto.Query

  alias HamsterTravel.Geo.{City, Region}
  alias HamsterTravel.Geo.Geonames.RegionCodes
  alias HamsterTravel.Repo

  defmodule FeaturesImportData do
    defstruct regions: [], cities: [], valid_region_codes: %{}
  end

  require Logger

  def process(features, country_code, translations) do
    Logger.info("Importing features for #{country_code}...")

    features =
      features
      |> String.split("\n")
      |> Enum.map(&String.split(String.trim(&1), "\t"))

    # we have to do 2 passes on features list because we must know in advance
    # which region codes are valid for the given country
    # geonames data has broken region codes that violate foreign key constraints
    valid_region_codes = collect_valid_region_codes(features)

    # now we parse features
    features =
      features
      |> Enum.reduce(
        %FeaturesImportData{regions: [], cities: [], valid_region_codes: valid_region_codes},
        fn feature, import_data ->
          parse_feature(feature, import_data, translations)
        end
      )

    region_links = RegionCodes.prepare(features.regions, country_code)

    {regions_count, _} =
      Repo.insert_all(
        Region,
        features.regions,
        on_conflict:
          update_query(Region, [:name, :country_code, :region_code, :lat, :lon, :updated_at]),
        conflict_target: :geonames_id
      )

    :ok = RegionCodes.restore(region_links)

    Logger.info("Imported #{regions_count} regions for #{country_code}")

    cities_count =
      features.cities
      # insert data in chunks as cities count might exceed postgres parameter limit
      |> Enum.chunk_every(500)
      |> Enum.reduce(0, fn chunk, overall_count ->
        {cities_count, _} =
          Repo.insert_all(
            City,
            chunk,
            on_conflict:
              update_query(City, [
                :name,
                :country_code,
                :region_code,
                :lat,
                :lon,
                :population,
                :time_zone,
                :updated_at
              ]),
            conflict_target: :geonames_id
          )

        cities_count + overall_count
      end)

    Logger.info("Imported #{cities_count} cities for #{country_code}")
    {:ok, %{regions: regions_count, cities: cities_count}}
  end

  # Retain saved names and time zones when a dump omits them.
  defp update_query(schema, fields) do
    replacements =
      Enum.map(fields, fn
        :time_zone ->
          {:time_zone, dynamic([row], fragment("COALESCE(EXCLUDED.time_zone, ?)", row.time_zone))}

        field ->
          {field, dynamic(fragment("EXCLUDED.?", identifier(^Atom.to_string(field))))}
      end)

    from(row in schema,
      update: [set: ^replacements],
      update: [set: [name_ru: fragment("COALESCE(EXCLUDED.name_ru, ?)", row.name_ru)]]
    )
  end

  defp parse_feature(
         [
           geoname_id,
           name,
           _,
           _,
           lat,
           lon,
           feature_class,
           feature_code,
           country_code,
           _,
           admin1_code,
           _,
           _,
           _,
           population,
           _,
           _,
           time_zone,
           _
         ],
         %FeaturesImportData{} = import_data,
         translations
       ) do
    admin1_code = nilify_invalid_region_code(admin1_code, import_data.valid_region_codes)

    {lat, _} = Float.parse(lat)
    {lon, _} = Float.parse(lon)

    geo_map = %{
      name: name,
      name_ru: Map.get(translations, geoname_id),
      country_code: country_code,
      region_code: admin1_code,
      geonames_id: geoname_id,
      lat: lat,
      lon: lon,
      inserted_at: NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second),
      updated_at: NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second)
    }

    case {feature_class, feature_code} do
      {"A", "ADM1"} ->
        Map.replace(import_data, :regions, [geo_map | import_data.regions])

      {"P", _} ->
        population = String.to_integer(population)

        if population >= 5 do
          geo_map =
            Map.merge(geo_map, %{population: population, time_zone: blank_to_nil(time_zone)})

          Map.replace(import_data, :cities, [geo_map | import_data.cities])
        else
          import_data
        end

      {_, _} ->
        import_data
    end
  end

  defp parse_feature(_, import_data, _) do
    import_data
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp collect_valid_region_codes(features) do
    features
    |> Enum.reduce(%{}, fn arr, acc ->
      region_code = Enum.at(arr, 10)

      feature_class = Enum.at(arr, 6)
      feature_code = Enum.at(arr, 7)

      if feature_class == "A" && feature_code == "ADM1" do
        Map.put(acc, region_code, true)
      else
        acc
      end
    end)
  end

  defp nilify_invalid_region_code(region_code, valid_region_codes) do
    if Map.get(valid_region_codes, region_code) do
      region_code
    else
      nil
    end
  end
end
