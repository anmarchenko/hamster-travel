defmodule AtlasGDP do
  @moduledoc """
  Generate a reviewable, single-year snapshot of nominal GDP per capita.
  Take the UN's latest annual edition and fill gaps from the same reference year.
  """

  import SweetXml

  @un "https://unstats.un.org/unsd/amaapi/api/file/9"
  @bank "https://api.worldbank.org/v2/country/all/indicator/NY.GDP.PCAP.CD"
  @imf "https://www.imf.org/external/datamapper/api/v1/NGDPDPC"

  @snapshot "priv/atlas/gdp_per_capita_usd_cents.json"

  def review(candidate, path) do
    current = @snapshot |> File.read!() |> Jason.decode!()

    if candidate == current do
      []
    else
      if candidate["year"] < current["year"], do: raise("GDP source year regressed")
      File.write!(path, [Jason.encode!(ordered(candidate), pretty: true), "\n"], [:exclusive])
      differences(current, candidate)
    end
  end

  defp ordered(map) when is_map(map) do
    map
    |> Enum.sort()
    |> Enum.map(fn {key, value} -> {key, ordered(value)} end)
    |> Jason.OrderedObject.new()
  end

  defp ordered(value), do: value

  defp differences(%{"year" => year} = current, %{"year" => year} = candidate) do
    old = by_country(current)
    new = by_country(candidate)

    for iso <- Enum.sort(Enum.uniq(Map.keys(old) ++ Map.keys(new))), old[iso] != new[iso] do
      [iso, "gdp_usd_cents", old[iso], new[iso], "UN / World Bank / IMF"]
    end
  end

  defp differences(current, candidate) do
    [["*", "gdp_year", current["year"], candidate["year"], "UN / World Bank / IMF"]]
  end

  defp by_country(data) do
    for {source, countries} <- Map.delete(data, "year"), {iso, cents} <- countries, into: %{} do
      {iso, [source, cents]}
    end
  end

  def fetch do
    {year, amounts} = un_table(download(@un))
    bank = download("#{@bank}?date=#{year}&format=json&per_page=1000") |> Jason.decode!()
    # The IMF's public download returns HTTP 403 to Req.
    {body, 0} = System.cmd("curl", ["-fsSL", "--max-time", "60", "#{@imf}?periods=#{year}"])
    imf = Jason.decode!(body)
    build(year, amounts, bank, imf)
  end

  defp download(url) do
    IO.puts(:stderr, "Reading #{url}")

    case Req.get(url, decode_body: false, receive_timeout: 30_000, max_retries: 2) do
      {:ok, %{status: 200, body: body}} -> body
      {:ok, %{status: status}} -> raise "#{url} returned HTTP #{status}"
      {:error, reason} -> raise "#{url} failed: #{Exception.message(reason)}"
    end
  end

  def un_table(workbook) do
    files = [~c"xl/sharedStrings.xml", ~c"xl/worksheets/sheet1.xml"]
    {:ok, contents} = :zip.extract(workbook, [:memory, file_list: files])
    documents = Map.new(contents)
    [strings, sheet] = Enum.map(files, &parse(Map.fetch!(documents, &1), dtd: :none))
    names = xpath(strings, ~x"//si/t/text()"ls)
    title = xpath(sheet, ~x"//c[@r='A1']/v/text()"i)
    "Per Capita GDP at current prices in US Dollars (all countries)" = Enum.fetch!(names, title)

    %{ref: ref, year: year} =
      sheet
      |> xpath(~x"//row[@r='3']/c[not(@t)]"l, ref: ~x"./@r"s, year: ~x"./v/text()"i)
      |> Enum.max_by(& &1.year)

    [_, column] = Regex.run(~r/^([A-Z]+)3$/, ref)
    unless year in 2024..Date.utc_today().year, do: raise("Unexpected GDP year")

    values =
      for row <- xpath(sheet, ~x"//row"l),
          number = xpath(row, ~x"./@r"s),
          String.to_integer(number) > 3,
          value = xpath(row, ~x"./c[@r='#{column}#{number}']/v/text()"s),
          value != "" do
        id = xpath(row, ~x"./c[@r='A#{number}']/v/text()"i)
        {id, Decimal.new(value)}
      end

    if length(values) != map_size(Map.new(values)), do: raise("Duplicate UN country IDs")
    {year, Map.new(values)}
  end

  def build(year, amounts, [%{"pages" => 1}, rows], %{"values" => %{"NGDPDPC" => imf}}) do
    date = Integer.to_string(year)

    bank =
      for %{
            "indicator" => %{"id" => "NY.GDP.PCAP.CD"},
            "countryiso3code" => iso3,
            "date" => ^date,
            "value" => value
          } <- rows,
          is_number(value),
          into: %{} do
        {iso3, value}
      end

    # UN 412 denotes Kosovo. Keep Tanzania mainland and Zanzibar out of the country totals.
    entries =
      for line <- File.stream!("test/support/test_data/geonames/countryInfo.txt"),
          !String.starts_with?(line, "#"),
          [iso, iso3, numeric, _, _, _, _, population | _] <- [String.split(line, "\t")],
          iso not in ~w(AN CS) and String.to_integer(population) > 0,
          id = if(iso == "XK", do: 412, else: String.to_integer(numeric)),
          result = select_value(amounts[id], bank[iso3], get_in(imf, [iso3, date])),
          result != nil do
        {source, value} = result
        {:ok, decimal} = Decimal.cast(value)
        cents = decimal |> Decimal.mult(100) |> Decimal.round() |> Decimal.to_integer()
        if cents <= 0, do: raise("Invalid GDP per capita for #{iso}")
        {iso, source, cents}
      end

    data = Enum.group_by(entries, &elem(&1, 1), fn {iso, _, cents} -> {iso, cents} end)

    if length(data["un"] || []) < 200 or map_size(bank) < 190 or map_size(imf) < 180,
      do: raise("Incomplete GDP per capita feed")

    Map.put(Map.new(data, fn {source, pairs} -> {source, Map.new(pairs)} end), "year", year)
  end

  defp select_value(un, _, _) when not is_nil(un), do: {"un", un}
  defp select_value(_, bank, _) when is_number(bank), do: {"world_bank", bank}
  defp select_value(_, _, imf) when is_number(imf), do: {"imf", imf}
  defp select_value(_, _, _), do: nil
end
