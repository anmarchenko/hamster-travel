defmodule HamsterTravel.Places.SearchPipelineTest do
  use ExUnit.Case, async: true

  alias HamsterTravel.Places.{ActivitySearch, HotelSearch, PlaceSuggestion, StationSearch}

  test "activities and hotels preserve primary matches when additional requests are limited" do
    caller = self()

    for {policy, purpose, category} <- [
          {ActivitySearch, :activity, "entertainment.museum"},
          {HotelSearch, :accommodation, "accommodation.hotel"}
        ] do
      place = %PlaceSuggestion{name: "Example", address: "Paris", category: category}

      client = %{
        request: fn endpoint, query, _options ->
          send(caller, {purpose, endpoint, query})
          {:ok, [place]}
        end,
        acquire: fn -> false end
      }

      assert {:ok, [^place]} =
               policy.search(
                 "Example",
                 [query: "Example", purpose: purpose, mode: :place, city: "Paris"],
                 client
               )

      assert_received {^purpose, "search", "Example"}
      refute_received {^purpose, _, _}
    end
  end

  test "a verified airport code finishes without reserving any further requests" do
    airport = %PlaceSuggestion{
      name: "Frankfurt Airport",
      address: "Frankfurt",
      category: "airport.international",
      airport_codes: ["FRA", "EDDF"],
      confidence: 0.0
    }

    client = %{
      request: fn "autocomplete", "FRA airport", options ->
        assert options[:country_codes] == []
        assert options[:city] == nil
        {:ok, [airport]}
      end,
      acquire: fn -> flunk("Verified codes should finish after the initial lookup") end
    }

    {query, options} =
      StationSearch.prepare_query("fra",
        purpose: :airport,
        query: "fra",
        mode: :place,
        city: "Tokyo",
        country_codes: ["JP"]
      )

    assert {:ok, [^airport]} = StationSearch.search(query, options, client)
  end

  test "failed initial requests propagate without starting recovery searches" do
    client = %{
      request: fn "search", "Example", _options -> {:error, :provider_error} end,
      acquire: fn -> flunk("A failed request should preserve its error") end
    }

    assert {:error, :provider_error} =
             HotelSearch.search(
               "Example",
               [query: "Example", purpose: :accommodation, mode: :place],
               client
             )
  end
end
