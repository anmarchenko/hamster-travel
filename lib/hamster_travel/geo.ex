defmodule HamsterTravel.Geo do
  @moduledoc """
  The Geo context.
  """

  use Boundary, deps: [HamsterTravel.{Repo, Utilities}], exports: [City, Country, Region]

  import Ecto.Query, warn: false

  alias HamsterTravel.Geo.{City, Country, Region}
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
