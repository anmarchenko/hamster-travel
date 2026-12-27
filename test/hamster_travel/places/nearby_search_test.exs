defmodule HamsterTravel.Places.NearbySearchTest do
  use ExUnit.Case, async: false

  alias HamsterTravel.Places
  alias HamsterTravel.Places.GeoapifySearch

  @bounds %{west: 13.3, south: 52.4, east: 13.5, north: 52.6}

  setup do
    previous = Application.fetch_env!(:hamster_travel, :places)
    req = Application.get_env(:hamster_travel, :places_req_options)

    Application.put_env(
      :hamster_travel,
      :places,
      Keyword.merge(previous, provider: GeoapifySearch, api_key: "test")
    )

    Application.put_env(:hamster_travel, :places_req_options, plug: {Req.Test, __MODULE__})

    on_exit(fn ->
      Application.put_env(:hamster_travel, :places, previous)

      if req,
        do: Application.put_env(:hamster_travel, :places_req_options, req),
        else: Application.delete_env(:hamster_travel, :places_req_options)
    end)
  end

  test "category discovery filters the viewport and returns named, localized points with addresses" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.request_path == "/v2/places"
      assert conn.query_params["filter"] == "rect:13.3,52.4,13.5,52.6"
      assert conn.query_params["bias"] == "proximity:13.4,52.5"
      assert conn.query_params["lang"] == "ru"
      assert conn.query_params["limit"] == "80"

      assert conn.query_params["categories"] ==
               "catering.restaurant,catering.fast_food,catering.food_court,commercial.supermarket,commercial.convenience"

      valid = feature()

      unnamed =
        put_in(valid, ["properties", "name_international"], %{})
        |> put_in(["properties", "name"], nil)

      invalid = put_in(valid, ["geometry", "coordinates"], [200, 100])
      Req.Test.json(conn, %{"features" => [valid, valid, unnamed, invalid, %{}]})
    end)

    assert {:ok, [place]} =
             Places.nearby_places(["restaurants", "groceries"], @bounds, language: "ru")

    assert place.name == "Магазин"
    assert place.address == "Market road, Berlin"
    assert place.provider_id == "market-1"
    assert place.lat == 52.5
    assert place.lon == 13.4
    assert Places.nearby_category(place.category) == "groceries"
  end

  test "unknown categories, global views and invalid bounds are rejected before HTTP" do
    Req.Test.stub(__MODULE__, fn _ ->
      flunk("Invalid queries must be rejected before requesting places")
    end)

    for {categories, bounds} <- [
          {[], @bounds},
          {["invalid"], @bounds},
          {["groceries"], %{}},
          {["cafes"], %{@bounds | east: 180}},
          {["sights"], %{@bounds | south: -91}},
          {["parks"], %{@bounds | west: "13"}},
          {["parks"], %{@bounds | west: 14}}
        ] do
      assert {:error, :invalid_query} = Places.nearby_places(categories, bounds)
    end
  end

  test "nearby duplicate listings merge while separate branches remain visible" do
    Req.Test.stub(__MODULE__, fn conn ->
      original = feature()

      duplicate =
        original
        |> put_in(["properties", "place_id"], "market-duplicate")
        |> put_in(["geometry", "coordinates"], [13.40001, 52.50001])

      branch =
        original
        |> put_in(["properties", "place_id"], "market-branch")
        |> put_in(["geometry", "coordinates"], [13.41, 52.51])

      Req.Test.json(conn, %{"features" => [original, duplicate, branch]})
    end)

    assert {:ok, places} = Places.nearby_places(["groceries"], @bounds)
    assert Enum.map(places, & &1.provider_id) == ["market-1", "market-branch"]
  end

  test "provider failures and rate limits are explicit and retryable" do
    for {status, error} <- [{429, :rate_limited}, {403, :unavailable}, {503, :provider_error}] do
      Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, status, "Unavailable"))
      assert {:error, ^error} = Places.nearby_places(["restaurants"], @bounds)
    end
  end

  test "category grouping respects the enabled filters for places in multiple categories" do
    categories = "catering.restaurant;catering.cafe"
    assert Places.nearby_category(categories, ["cafes"]) == "cafes"
    assert Places.nearby_category(categories, ["groceries"]) == nil
    assert Places.nearby_category("catering.restaurantevil") == nil
  end

  defp feature do
    %{
      "geometry" => %{"type" => "Point", "coordinates" => [13.4, 52.5]},
      "properties" => %{
        "name" => "Market",
        "name_international" => %{"ru" => "Магазин", "en" => "Market"},
        "formatted" => "Market road, Berlin",
        "place_id" => "market-1",
        "categories" => ["commercial.supermarket"]
      }
    }
  end
end
