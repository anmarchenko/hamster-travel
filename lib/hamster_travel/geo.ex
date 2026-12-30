defmodule HamsterTravel.Geo do
  @moduledoc """
  The Geo context.
  """

  use Boundary, deps: [HamsterTravel.{Repo, Utilities}], exports: [City, Country, Region]

  import Ecto.Query, warn: false

  alias HamsterTravel.Geo.{
    Capitals,
    City,
    Country,
    CountryProfile,
    Essentials,
    Gdp,
    Region
  }

  alias HamsterTravel.Repo

  @doc """
  Returns the list of countries.

  ## Examples

      iex> list_countries()
      [%Country{}, ...]

  """
  def list_countries do
    Repo.all(Country)
  end

  @spec travel_essentials(String.t()) :: map()
  def travel_essentials(iso), do: Essentials.for_country(iso, Date.utc_today())

  @spec country_profile(Country.t(), DateTime.t()) :: CountryProfile.t()
  def country_profile(%Country{iso: iso}, instant \\ DateTime.utc_now()) do
    CountryProfile.for_country(iso, instant)
  end

  @doc "Minutes ahead of or behind the home city for each destination offset."
  @spec time_differences(CountryProfile.t(), City.t() | nil, DateTime.t()) :: [integer()]
  def time_differences(profile, %City{} = city, instant) do
    case CountryProfile.city_offset(city.time_zone, city.country_code, instant) do
      nil -> []
      home -> Enum.map(profile.utc_offsets, &(&1 - home))
    end
  end

  def time_differences(_profile, nil, _instant), do: []

  @spec gdp_per_capita(Country.t()) :: Gdp.t() | nil
  defdelegate gdp_per_capita(country), to: Gdp, as: :for_country

  @doc "People per square kilometre of total area, before display rounding."
  @spec population_density(Country.t()) :: Decimal.t() | nil
  def population_density(%Country{population: population, area_km2: %Decimal{} = area})
      when is_integer(population) do
    if Decimal.gt?(area, 0), do: Decimal.div(population, area)
  end

  def population_density(_country), do: nil

  @type country_rank :: {position :: pos_integer(), total :: pos_integer()} | nil

  @type country_rankings :: %{
          area: country_rank(),
          population: country_rank(),
          density: country_rank(),
          gdp: country_rank()
        }

  @doc "Ranks each measure highest first. Ties share a position and missing values are excluded."
  @spec country_rankings(Country.t(), [Country.t()]) :: country_rankings()
  def country_rankings(country, countries) do
    %{
      area: rank(country.area_km2, countries, & &1.area_km2),
      population: rank(country.population, countries, & &1.population),
      density: rank(population_density(country), countries, &population_density/1),
      gdp: rank(Gdp.cents(country), countries, &Gdp.cents/1)
    }
  end

  @doc "Ranks a country against all atlas entries on its continent."
  @spec continent_rankings(Country.t(), [Country.t()]) :: country_rankings()
  def continent_rankings(country, countries) do
    country_rankings(country, Enum.filter(countries, &(&1.continent == country.continent)))
  end

  defp rank(nil, _countries, _measure), do: nil

  defp rank(value, countries, measure) do
    values = countries |> Enum.map(measure) |> Enum.reject(&is_nil/1)
    position = Enum.count(values, &Decimal.gt?(&1, value)) + 1
    {position, length(values)}
  end

  @doc """
  Returns the list of country ISO codes.
  """
  def list_country_iso_codes do
    Repo.all(from c in Country, select: c.iso, order_by: c.iso)
  end

  @doc """
  Gets a single country.

  Raises `Ecto.NoResultsError` if the Country does not exist.

  ## Examples

      iex> get_country!(123)
      %Country{}

      iex> get_country!(456)
      ** (Ecto.NoResultsError)

  """
  def get_country!(id), do: Repo.get!(Country, id)

  def find_country_by_geonames_id(geonames_id) do
    Repo.get_by(Country, geonames_id: geonames_id)
  end

  def find_country_by_iso(iso) do
    Repo.get_by(Country, iso: iso)
  end

  @doc """
  Gets a single region.

  Raises `Ecto.NoResultsError` if the Region does not exist.

  ## Examples

      iex> get_region!(123)
      %Region{}

      iex> get_region!(456)
      ** (Ecto.NoResultsError)

  """
  def get_region!(id), do: Repo.get!(Region, id)

  def find_region_by_geonames_id(geonames_id) do
    Repo.get_by(Region, geonames_id: geonames_id)
  end

  def find_region_by_code_and_country(region_code, country_code) do
    Repo.get_by(Region, country_code: country_code, region_code: region_code)
  end

  @doc """
  Gets a single city.

  Raises `Ecto.NoResultsError` if the City does not exist.

  ## Examples

      iex> get_city!(123)
      %City{}

      iex> get_city!(456)
      ** (Ecto.NoResultsError)

  """
  def get_city!(id), do: Repo.get!(City, id)

  def get_city(id) do
    query =
      from(
        c in City,
        where: c.id == ^id,
        preload: [:country],
        left_join: r in Region,
        on: c.region_code == r.region_code and c.country_code == r.country_code,
        select: %{c | region_name: r.name, region_name_ru: r.name_ru}
      )

    Repo.one(query)
  end

  def find_city_by_geonames_id(geonames_id) do
    query =
      from(
        c in city_preloading_query(),
        where: c.geonames_id == ^geonames_id
      )

    Repo.one(query)
  end

  def search_cities(search_term) do
    search_term = "#{search_term}%"

    # determine if search term starts with cyrillic letter
    is_cyrillic = String.match?(search_term, ~r/^[а-яА-Я]/)

    # set the correct column to search (name or name_ru)
    column = if is_cyrillic, do: :name_ru, else: :name

    query =
      from(
        c in city_preloading_query(),
        where: ilike(field(c, ^column), ^search_term),
        order_by: [desc: fragment("? % ?", ^search_term, field(c, ^column)), desc: c.population],
        limit: 10
      )

    Repo.all(query)
  end

  def city_text(city) do
    case Gettext.get_locale(HamsterTravel.Utilities.Gettext) do
      "ru" ->
        [
          city.name_ru || city.name,
          city.region_name_ru || city.region_name,
          country_name(city.country, "ru")
        ]
        |> join_location_parts()

      _ ->
        [city.name, city.region_name, city.country.name]
        |> join_location_parts()
    end
  end

  def country_name(country) do
    country_name(country, Gettext.get_locale(HamsterTravel.Utilities.Gettext))
  end

  def country_name(country, "ru") do
    country.name_ru || country.name
  end

  def country_name(country, _locale) do
    country.name
  end

  @spec capital_names(Country.t()) :: [String.t()]
  def capital_names(%Country{iso: iso}) do
    Capitals.names(iso, Gettext.get_locale(HamsterTravel.Utilities.Gettext))
  end

  def city_name(city) do
    city_name(city, Gettext.get_locale(HamsterTravel.Utilities.Gettext))
  end

  def city_name(nil, _locale) do
    Gettext.gettext(HamsterTravel.Utilities.Gettext, "Unknown city")
  end

  def city_name(city, "ru") do
    city.name_ru || city.name
  end

  def city_name(city, _locale) do
    city.name
  end

  def city_preloading_query do
    from c in City,
      preload: [:country],
      left_join: r in Region,
      on: c.region_code == r.region_code and c.country_code == r.country_code,
      select: %{c | region_name: r.name, region_name_ru: r.name_ru}
  end

  defp join_location_parts(parts) do
    parts
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(", ")
  end

  @spec import_geonames() :: {:ok, map()} | {:error, term()}
  defdelegate import_geonames(), to: HamsterTravel.Geo.Geonames, as: :import
end
