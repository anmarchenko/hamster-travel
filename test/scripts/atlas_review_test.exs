Code.require_file("../../scripts/atlas_review.exs", __DIR__)

defmodule AtlasReviewTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  @capital ["IS", "capital", ["Reykjavík"], "Reykjavik", "GeoNames"]
  @language ["CH", "official", ~w(de fr it rm), ~w(de fr it), "CLDR"]
  @open ["IT", "capitals", ["Rome"], ["Milan"], "REST Countries"]
  @new ["FR", "official", ["fr"], ["en", "fr"], "CLDR"]

  test "only known exact pairs and cosmetic name differences leave the review queue" do
    rows = [
      @capital,
      @language,
      ["TO", "capitals", ["Nukuʻalofa"], ["Nuku'alofa"], "REST Countries"],
      ["MN", "native", "Монгол Улс", "Монгол улс", "Annexare"],
      ["BR", "capital", ["Brasília"], "BRASILIA", "GeoNames"],
      ["WF", "capitals", ["Mata Utu"], ["Mata-Utu"], "REST Countries"]
    ]

    assert %{action: [], all: all} = AtlasReview.review(rows, [])
    assert Enum.frequencies_by(all, &Enum.at(&1, 5)) == %{"known" => 1, "cosmetic" => 5}
    assert Enum.map(all, &Enum.take(&1, 5)) == Enum.sort(rows)
  end

  test "keeps script changes, multiple seats, prefixes, GDP and time zones visible" do
    rows = [
      ["LK", "native", "ශ්‍රී ලංකාව", "ශ්රී ලංකාව", "Annexare"],
      ["BO", "capitals", ["La Paz", "Sucre"], ["Sucré", "Other"], "REST Countries"],
      ["XX", "phone", ["123"], ["12-3"], "Annexare"],
      ["DE", "gdp_usd_cents", ["un", 123], ["un", 124], "UN / World Bank / IMF"],
      ["*", "tzdb", "2026d", "2026z", "IANA"],
      @new
    ]

    report = AtlasReview.review(rows, [])
    assert length(report.action) == length(rows)
    assert Enum.all?(report.action, &(Enum.at(&1, 5) == "new"))
  end

  test "a change on either side or a new source reopens an exception" do
    for changed <- [List.replace_at(@language, 2, ["de"]), List.replace_at(@language, 3, ["fr"])] do
      assert %{action: [row]} = AtlasReview.review([changed], [@language])
      assert Enum.at(row, 5) == "changed"
    end

    other = List.replace_at(@language, 4, "Another source")
    assert %{action: [[_, _, _, _, _, "new", _]]} = AtlasReview.review([other], [])
  end

  test "reports a disappeared exception once and flags unresolved findings again" do
    report = AtlasReview.review([@open, @new], [@language, @capital, @open, @new])
    assert Enum.map(report.action, &Enum.at(&1, 5)) == ~w(cleared unresolved unresolved)
    assert Enum.map(report.all, &Enum.take(&1, 5)) == [@new, @open]
    assert %{action: []} = AtlasReview.review([@language], [])
  end

  test "reopens a reviewed capital if the atlas reverts or the source changes" do
    seat = ["GS", "capital", ["King Edward Point"], "Grytviken", "GeoNames"]
    assert %{action: []} = AtlasReview.review([seat], [])

    for row <- [List.replace_at(seat, 2, []), List.replace_at(seat, 3, "Another city")] do
      assert %{action: [[_, _, _, _, _, "changed", _]]} = AtlasReview.review([row], [seat])
    end
  end

  @tag :tmp_dir
  test "round trips full history and accepts original five-field comparison reports", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "audit.jsonl")

    on_exit(fn ->
      File.rm(path)
      File.rm(path <> ".all.jsonl")
    end)

    rows = [@language, @new, @capital]
    report = AtlasReview.review(rows, [])
    assert capture_io(fn -> AtlasReview.write(path, report) end) =~ "1 new"
    assert File.read!(path) |> Jason.decode!() |> Enum.at(5) == "new"
    assert AtlasReview.previous(path) == Enum.sort(rows)
    assert AtlasReview.previous(path <> ".all.jsonl") == Enum.sort(rows)

    assert %{action: [[_, _, _, _, _, "unresolved", _]]} =
             AtlasReview.review(rows, AtlasReview.previous(path))

    assert_raise File.Error, fn -> AtlasReview.write(path, report) end
    File.rm!(path <> ".all.jsonl")
    File.write!(path, Jason.encode!(@language))
    assert AtlasReview.previous(path) == [@language]

    assert_raise RuntimeError, ~r/Duplicate/, fn ->
      AtlasReview.review([@language, @language], [])
    end
  end
end
