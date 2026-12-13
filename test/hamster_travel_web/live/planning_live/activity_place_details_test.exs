defmodule HamsterTravelWeb.Planning.ActivityPlaceDetailsTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Places.PlaceDetails
  alias HamsterTravelWeb.Planning.ActivityPlaceDetails

  test "localizes hours while preserving schedule rules and quoted comments" do
    Gettext.with_locale(HamsterTravel.Utilities.Gettext, "ru", fn ->
      assert ActivityPlaceDetails.opening_hours("Mo,We-Su 09:00-18:00; Tu off; PH off") ==
               "пн, ср-вс 09:00-18:00\nвт закрыто\nпраздничные дни закрыто"

      assert ActivityPlaceDetails.opening_hours("24/7") == "Круглосуточно"

      assert ActivityPlaceDetails.opening_hours(~s(Mo[1] sunrise-sunset "Mo appointment")) ==
               ~s(пн[1] восход-закат "Mo appointment")
    end)
  end

  test "generated description escapes provider text and credits the Wikipedia article" do
    details = %PlaceDetails{
      introduction: "Museum <script>alert('x')</script>",
      wikipedia_url: "https://en.wikipedia.org/wiki/Louvre",
      opening_hours: "Mo 09:00-18:00"
    }

    html = ActivityPlaceDetails.description(details)
    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ ~s(href="https://en.wikipedia.org/wiki/Louvre")
    assert html =~ "CC BY-SA 4.0"
    assert html =~ "Opening hours"
    assert ActivityPlaceDetails.description(%PlaceDetails{}) == ""
  end

  test "only empty rich text is eligible for automatic filling" do
    for html <- [nil, "", "  ", "<p></p>", "<p><br></p>", "<p>&nbsp;</p>"] do
      assert ActivityPlaceDetails.empty_description?(html)
    end

    for html <- [
          "<p>Notes</p>",
          ~s(<p><img src="https://example.test/photo"></p>),
          "<hr>",
          "<ul><li><input type=checkbox></li></ul>"
        ] do
      refute ActivityPlaceDetails.empty_description?(html)
    end
  end
end
