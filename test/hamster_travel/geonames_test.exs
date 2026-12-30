defmodule HamsterTravel.GeonamesTest do
  use HamsterTravel.DataCase

  import HamsterTravel.GeoFixtures

  alias HamsterTravel.Geo
  alias HamsterTravel.Geo.{City, Country, Geonames, Region}
  alias HamsterTravel.Geo.Geonames.{Client, Countries, Features}

  test "extracts ZIP data by filename regardless of entry order" do
    features = fixture("features_de.txt")

    {:ok, {_, zip}} =
      :zip.create(~c"DE.zip", [{~c"DE.txt", features}, {~c"readme.txt", "readme"}], [:memory])

    Req.Test.stub(Geonames, fn conn ->
      conn |> Plug.Conn.put_resp_content_type("application/zip") |> Plug.Conn.resp(200, zip)
    end)

    assert {:ok, ^features} = Client.fetch_features_for_country("DE")
  end

  test "rejects corrupt ZIPs, missing country entries, and invalid text" do
    for body <- ["PKbroken", "<html>error</html>", ""] do
      Req.Test.stub(Geonames, &Req.Test.text(&1, body))
      assert {:error, _reason} = Client.fetch_features_for_country("DE")
    end

    {:ok, {_, zip}} = :zip.create(~c"DE.zip", [{~c"readme.txt", "readme"}], [:memory])
    Req.Test.stub(Geonames, &Plug.Conn.resp(&1, 200, zip))
    assert {:error, :missing_country_file} = Client.fetch_features_for_country("DE")
  end

  test "an empty country dump fails without removing existing countries" do
    geonames_fixture()
    before_count = Repo.aggregate(Country, :count)
    Req.Test.stub(Geonames, &Req.Test.text(&1, "# empty\n"))

    assert {:error, :empty_countries} = Countries.import()
    assert Repo.aggregate(Country, :count) == before_count
  end

  test "refresh preserves city IDs, missing records, and existing Russian translations" do
    geonames_fixture()
    berlin = Geo.find_city_by_geonames_id("2950159")
    region = Geo.find_region_by_geonames_id("2950157")
    Repo.update!(Ecto.Changeset.change(berlin, time_zone: nil))
    before_ids = Repo.all(from(city in City, select: city.id))

    # Keep only Berlin and the region rows; previously imported cities remain valid.
    features =
      fixture("features_de.txt")
      |> String.split("\n")
      |> Enum.filter(&(String.starts_with?(&1, "2950159\t") or String.contains?(&1, "\tADM1\t")))
      |> Enum.join("\n")

    stub_germany(features, "1\t999999999\ten\tUnrelated\t\t\t\t\t\t\n")
    assert {:ok, _counts} = Features.import("DE")

    assert Geo.find_city_by_geonames_id("2950159").id == berlin.id
    assert Repo.get!(City, berlin.id).time_zone == "Europe/Berlin"
    assert Repo.get!(City, berlin.id).name_ru == berlin.name_ru
    assert Repo.get!(Region, region.id).name_ru == region.name_ru
    assert Repo.all(from(city in City, select: city.id)) |> Enum.sort() == Enum.sort(before_ids)
  end

  test "a blank zone in a refresh preserves the city's previous time zone" do
    geonames_fixture()
    features = String.replace(fixture("features_de.txt"), "\tEurope/Berlin\t", "\t\t")
    stub_germany(features, fixture("alternate_names_de.txt"))

    assert {:ok, _counts} = Features.import("DE")
    assert Geo.find_city_by_geonames_id("2950159").time_zone == "Europe/Berlin"
  end

  test "a translation download failure leaves that country's geography untouched" do
    geonames_fixture()
    before = Repo.all(City)

    Req.Test.stub(Geonames, fn conn ->
      if String.contains?(conn.request_path, "alternatenames") do
        Plug.Conn.resp(conn, 404, "missing")
      else
        Req.Test.text(conn, String.replace(fixture("features_de.txt"), "Berlin", "Changed"))
      end
    end)

    assert {:error, :network} = Features.import("DE")
    assert Repo.all(City) == before
  end

  test "a reused region code retains the retired region and cities missing from the dump" do
    geonames_fixture()
    berlin = Geo.find_city_by_geonames_id("2950159")
    old_region = Geo.find_region_by_geonames_id("2950157")
    before_city_count = Repo.aggregate(City, :count)
    rows = feature_rows()
    new_city = Enum.find(rows, &(hd(&1) == berlin.geonames_id))
    new_city = new_city |> List.replace_at(0, "999999998") |> List.replace_at(1, "New city")

    features =
      rows
      |> Enum.reject(&(hd(&1) == berlin.geonames_id))
      |> Enum.map(fn
        ["2950157" | _] = row ->
          row |> List.replace_at(0, "999999997") |> List.replace_at(1, "New region")

        row ->
          row
      end)
      |> then(&[new_city | &1])
      |> encode_features()

    stub_germany(features, fixture("alternate_names_de.txt"))
    assert {:ok, _counts} = Features.import("DE")

    retired = Repo.get!(Region, old_region.id)
    assert retired.geonames_id == old_region.geonames_id
    assert retired.region_code == "geonames:2950157"
    assert Repo.get!(City, berlin.id).region_code == retired.region_code
    assert Geo.get_city(berlin.id).region_name == old_region.name
    assert Geo.find_region_by_geonames_id("999999997").region_code == old_region.region_code
    assert Geo.find_city_by_geonames_id("999999998").region_name == "New region"
    assert Repo.aggregate(City, :count) == before_city_count + 1
    region_count = Repo.aggregate(Region, :count)
    assert {:ok, _counts} = Features.import("DE")
    assert Repo.aggregate(Region, :count) == region_count
  end

  test "region code changes preserve the association of cities missing from the dump" do
    geonames_fixture()
    berlin = Geo.find_city_by_geonames_id("2950159")
    region = Geo.find_region_by_geonames_id("2950157")

    features =
      feature_rows()
      |> Enum.reject(&(hd(&1) == berlin.geonames_id))
      |> Enum.map(fn
        ["2950157" | _] = row -> List.replace_at(row, 10, "99")
        row -> row
      end)
      |> encode_features()

    stub_germany(features, fixture("alternate_names_de.txt"))
    assert {:ok, _counts} = Features.import("DE")
    assert Repo.get!(Region, region.id).region_code == "99"
    assert Repo.get!(City, berlin.id).region_code == "99"
    assert Geo.get_city(berlin.id).region_name == region.name
  end

  test "a failed city write rolls back staged region codes and city associations" do
    geonames_fixture()
    berlin = Geo.find_city_by_geonames_id("2950159")
    region = Geo.find_region_by_geonames_id("2950157")

    features =
      feature_rows()
      |> Enum.map(fn
        ["2950157" | _] = row -> List.replace_at(row, 10, "99")
        ["2950159" | _] = row -> List.replace_at(row, 1, String.duplicate("x", 256))
        row -> row
      end)
      |> encode_features()

    stub_germany(features, fixture("alternate_names_de.txt"))
    assert_raise Postgrex.Error, fn -> Features.import("DE") end
    assert Repo.get!(Region, region.id).region_code == region.region_code
    assert Repo.get!(City, berlin.id).region_code == berlin.region_code
  end

  test "the full update returns counts and reports a country download failure" do
    country =
      fixture("countryInfo.txt")
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "DE\t"))

    Req.Test.stub(Geonames, fn conn ->
      case conn.request_path do
        "/export/dump/countryInfo.txt" ->
          Req.Test.text(conn, country)

        "/export/dump/DE.zip" ->
          Req.Test.text(conn, fixture("features_de.txt"))

        "/export/dump/alternatenames/DE.zip" ->
          Req.Test.text(conn, fixture("alternate_names_de.txt"))
      end
    end)

    assert {:ok, %{before: %{cities: 0}, after: %{countries: 1, cities: cities}}} =
             Geonames.import()

    assert cities > 0

    Req.Test.stub(Geonames, fn conn ->
      if String.ends_with?(conn.request_path, "countryInfo.txt"),
        do: Req.Test.text(conn, country),
        else: Plug.Conn.resp(conn, 404, "missing")
    end)

    assert {:error, {"DE", "HTTP error: 404"}} = Geonames.import()
    assert Repo.aggregate(City, :count) == cities
  end

  defp fixture(file), do: File.read!("test/support/test_data/geonames/#{file}")

  defp feature_rows do
    fixture("features_de.txt")
    |> String.split("\n", trim: true)
    |> Enum.map(&String.split(&1, "\t"))
  end

  defp encode_features(rows), do: Enum.map_join(rows, "\n", &Enum.join(&1, "\t"))

  defp stub_germany(features, translations) do
    Req.Test.stub(Geonames, fn conn ->
      if String.contains?(conn.request_path, "alternatenames"),
        do: Req.Test.text(conn, translations),
        else: Req.Test.text(conn, features)
    end)
  end
end
