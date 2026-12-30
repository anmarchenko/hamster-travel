Code.require_file("../../scripts/atlas_gdp.exs", __DIR__)

defmodule AtlasGDPTest do
  use ExUnit.Case, async: true

  test "reads the most recent UN year and skips countries without that year" do
    names =
      "<sst><si><t>Per Capita GDP at current prices in US Dollars (all countries)</t></si></sst>"

    sheet = """
    <sheetData>
      <row r="1"><c r="A1" t="s"><v>0</v></c></row>
      <row r="3"><c r="C3"><v>2023</v></c><c r="D3"><v>2024</v></c></row>
      <row r="4"><c r="A4"><v>4</v></c><c r="D4"><v>321.63</v></c></row>
      <row r="5"><c r="A5"><v>8</v></c><c r="C5"><v>654</v></c></row>
    </sheetData>
    """

    files = [{~c"xl/sharedStrings.xml", names}, {~c"xl/worksheets/sheet1.xml", sheet}]
    {:ok, {_, workbook}} = :zip.create(~c"test.xlsx", files, [:memory])
    assert AtlasGDP.un_table(workbook) == {2024, %{4 => Decimal.new("321.63")}}
  end

  @tag :tmp_dir
  test "only writes a candidate for real changes and groups annual updates", %{tmp_dir: dir} do
    current = File.read!("priv/atlas/gdp_per_capita_usd_cents.json") |> Jason.decode!()
    path = Path.join(dir, "candidate.json")

    on_exit(fn ->
      File.rm(path)
      File.rm(path <> ".next")
    end)

    assert AtlasGDP.review(current, path) == []
    refute File.exists?(path)

    updated = update_in(current["un"]["DE"], &(&1 + 1))
    assert [["DE", "gdp_usd_cents", ["un", old], ["un", new], _]] = AtlasGDP.review(updated, path)
    assert new == old + 1
    assert Jason.decode!(File.read!(path)) == updated
    annual = Map.update!(current, "year", &(&1 + 1))
    assert [["*", "gdp_year", _, _, _]] = AtlasGDP.review(annual, path <> ".next")

    assert_raise RuntimeError, ~r/regressed/, fn ->
      AtlasGDP.review(%{current | "year" => 2020}, path)
    end
  end

  test "rejects incomplete feeds" do
    assert_raise RuntimeError, ~r/Incomplete/, fn ->
      AtlasGDP.build(2024, %{}, [%{"pages" => 1}, []], %{"values" => %{"NGDPDPC" => %{}}})
    end
  end
end
