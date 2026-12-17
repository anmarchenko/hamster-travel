defmodule HamsterTravel.PlacesTest do
  use ExUnit.Case, async: false

  alias HamsterTravel.Places
  alias HamsterTravel.Places.{GeoapifySearch, PlaceSuggestion, RequestLimiter}

  setup do
    previous = Application.get_env(:hamster_travel, :places)
    previous_req = Application.get_env(:hamster_travel, :places_req_options)
    config = Keyword.merge(previous, api_key: "test-key", provider: GeoapifySearch)
    Application.put_env(:hamster_travel, :places, config)
    Application.put_env(:hamster_travel, :places_req_options, plug: {Req.Test, __MODULE__})

    on_exit(fn ->
      Application.put_env(:hamster_travel, :places, previous)

      if previous_req,
        do: Application.put_env(:hamster_travel, :places_req_options, previous_req),
        else: Application.delete_env(:hamster_travel, :places_req_options)
    end)

    :ok
  end

  test "place search sends bounded, localized amenity requests and normalizes results" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["text"] == "Louvre"
      assert conn.query_params["type"] == "amenity"
      assert conn.query_params["lang"] == "ru"
      assert conn.query_params["limit"] == "10"
      assert conn.query_params["bias"] == "proximity:2.33,48.86"

      Req.Test.json(conn, %{
        "results" => [
          %{
            "name" => "Louvre",
            "formatted" => "Paris, France",
            "lat" => 48.86,
            "lon" => 2.33,
            "place_id" => "museum-1",
            "category" => "entertainment.museum",
            "result_type" => "amenity"
          },
          %{"formatted" => nil}
        ]
      })
    end)

    assert {:ok, [%PlaceSuggestion{name: "Louvre", provider_id: "museum-1"} = result]} =
             Places.suggest_places(" Louvre ", language: "ru", bias: {48.86, 2.33})

    assert result.lat == 48.86
    assert result.lon == 2.33
    assert result.address == "Paris, France"
  end

  test "address search does not restrict to amenities and tolerates missing optional fields" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      refute Map.has_key?(conn.query_params, "type")
      assert conn.query_params["bias"] == "countrycode:none"
      assert conn.query_params["lang"] == "en"

      Req.Test.json(conn, %{
        "results" => [%{"formatted" => "Rue de Rivoli", "result_type" => "street"}]
      })
    end)

    assert {:ok, [%PlaceSuggestion{name: "Rue de Rivoli"} = result]} =
             Places.suggest_addresses("Rue de Rivoli", language: "unsupported", bias: {1000, 0})

    assert %{"lat" => nil, "lon" => nil} = PlaceSuggestion.location_attrs(result, :address)
  end

  test "activity name searches exclude lodging, rail stations and airports before limiting results" do
    Req.Test.stub(__MODULE__, fn conn ->
      rows =
        Enum.map(
          ~w(accommodation.hotel accommodation.hostel airport airport.terminal public_transport.train
            public_transport.subway.entrance public_transport.light_rail public_transport.monorail),
          &%{"name" => "Excluded", "formatted" => "Tokyo", "category" => &1}
        )

      Req.Test.json(conn, %{
        "results" => rows ++ [%{"name" => "Pokemon Cafe", "formatted" => "Nihonbashi, Tokyo"}]
      })
    end)

    assert {:ok, [%{name: "Pokemon Cafe"}]} = Places.suggest_places("Pokemon")
    assert {:ok, [%{name: "Pokemon Cafe"}]} = Places.search_places("Pokemon")
    assert {:ok, [%{name: "Excluded"} | _]} = Places.suggest_addresses("Pokemon")
  end

  test "uncategorized lodging and transport names are excluded while categorized attractions survive" do
    for name <- [
          "Hilton Hotel",
          "Haneda Airport Terminal 3",
          "Tokyo Station",
          "Tokyo Station;Exit M12",
          "Аэропорт Ханеда",
          "Казанский вокзал",
          "Отель Хилтон",
          "Станция метро Тверская"
        ] do
      refute PlaceSuggestion.activity_place?(%PlaceSuggestion{name: name, address: "Address"})
    end

    for {name, category} <- [
          {"Hotel des Invalides", "entertainment.museum"},
          {"Airport Museum", "entertainment.museum"},
          {"Station Café", "catering.cafe"},
          {"Stationery shop", "commercial"},
          {"Shibuya Crossing", nil},
          {"Unknown place", nil}
        ] do
      assert PlaceSuggestion.activity_place?(%PlaceSuggestion{
               name: name,
               address: "Address",
               category: category
             })
    end
  end

  test "excluded categories match complete category paths and any semicolon-separated category" do
    refute PlaceSuggestion.activity_place?(%PlaceSuggestion{
             name: "Place",
             address: "Address",
             category: " tourism.sights;ACCOMMODATION.HOTEL "
           })

    assert PlaceSuggestion.activity_place?(%PlaceSuggestion{
             name: "Place",
             address: "Address",
             category: "airport_museum"
           })
  end

  test "hotel search has its own category policy for prefix and full queries" do
    Req.Test.stub(__MODULE__, fn conn ->
      Req.Test.json(conn, %{
        "results" => [
          %{
            "name" => "Hilton Tokyo",
            "formatted" => "Tokyo",
            "category" => "accommodation.hotel"
          },
          %{
            "name" => "Family hostel",
            "formatted" => "Tokyo",
            "category" => "accommodation.hostel"
          },
          %{
            "name" => "Tokyo Station",
            "formatted" => "Tokyo",
            "category" => "public_transport.train"
          },
          %{"name" => "Cafe Hilton", "formatted" => "Tokyo", "category" => "catering.cafe"}
        ]
      })
    end)

    for operation <- [:suggest_places, :search_places] do
      assert {:ok, hotels} = apply(Places, operation, ["Hilton", [purpose: :accommodation]])
      assert Enum.map(hotels, & &1.name) == ["Hilton Tokyo", "Family hostel"]
      assert {:ok, [%{name: "Cafe Hilton"}]} = apply(Places, operation, ["Hilton", []])
    end
  end

  test "no credentials, short queries, and invalid input never require a provider request" do
    config = Keyword.put(Application.get_env(:hamster_travel, :places), :api_key, nil)
    Application.put_env(:hamster_travel, :places, config)
    refute Places.available?()
    assert Places.suggest_places("Louvre") == {:error, :unavailable}
    assert Places.suggest_places(" a ") == {:ok, []}
    assert Places.suggest_addresses(nil) == {:error, :invalid_query}
    assert Places.suggest_addresses(String.duplicate("x", 257)) == {:error, :invalid_query}
  end

  test "uncategorized candidates use cached details to exclude hotel brands and retain landmarks" do
    owner = self()
    hotel_id = "cabin-#{System.unique_integer([:positive])}"
    landmark_id = "crossing-#{System.unique_integer([:positive])}"

    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      if conn.request_path == "/v2/place-details" do
        id = conn.query_params["id"]
        send(owner, {:classification, id})
        category = if id == hotel_id, do: "accommodation.hotel", else: "tourism.attraction"

        Req.Test.json(conn, %{
          "features" => [
            %{"properties" => %{"feature_type" => "details", "categories" => [category]}}
          ]
        })
      else
        Req.Test.json(conn, %{
          "results" => [
            %{"name" => "First Cabin Haneda", "formatted" => "Tokyo", "place_id" => hotel_id},
            %{"name" => "Shibuya Crossing", "formatted" => "Tokyo", "place_id" => landmark_id}
          ]
        })
      end
    end)

    assert {:ok, [%{name: "Shibuya Crossing"}]} = Places.suggest_places("Tokyo")
    assert_receive {:classification, ^hotel_id}
    assert_receive {:classification, ^landmark_id}
    assert {:ok, [%{name: "Shibuya Crossing"}]} = Places.search_places("Tokyo")
    refute_receive {:classification, _}
    assert {:ok, [%{name: "First Cabin Haneda"}, _]} = Places.suggest_addresses("Tokyo")
    refute_receive {:classification, _}
  end

  test "failed classification preserves categorized results and leaves unverified candidates out" do
    Req.Test.stub(__MODULE__, fn conn ->
      if conn.request_path == "/v2/place-details" do
        Plug.Conn.send_resp(conn, 503, "Unavailable")
      else
        Req.Test.json(conn, %{
          "results" => [
            %{"name" => "Unknown", "formatted" => "Tokyo", "place_id" => "failed-classification"},
            %{"name" => "Pokemon Cafe", "formatted" => "Tokyo", "category" => "catering.cafe"}
          ]
        })
      end
    end)

    assert {:ok, [%{name: "Pokemon Cafe"}]} = Places.suggest_places("Tokyo")
  end

  test "quota, authorization, malformed results, and HTTP failures return safe errors" do
    for {status, expected} <- [{429, :rate_limited}, {403, :unavailable}, {500, :provider_error}] do
      Req.Test.stub(__MODULE__, &Plug.Conn.resp(&1, status, "private upstream details"))
      assert Places.suggest_places("Louvre") == {:error, expected}
    end

    Req.Test.stub(__MODULE__, &Req.Test.json(&1, %{"unexpected" => true}))
    assert Places.suggest_addresses("Paris") == {:error, :provider_error}
    Req.Test.stub(__MODULE__, &Req.Test.transport_error(&1, :timeout))
    assert Places.suggest_addresses("Paris") == {:error, :provider_error}
  end

  test "only precise valid points become saved coordinates, including zero" do
    point = %PlaceSuggestion{
      name: "Point",
      address: "Address",
      lat: 0.0,
      lon: 0.0,
      kind: "building"
    }

    attrs = PlaceSuggestion.location_attrs(point, :address)
    assert attrs["lat"] == 0.0
    assert attrs["lon"] == 0.0
    assert attrs["location_source"] == "geoapify_address"

    assert %{"lat" => nil} = PlaceSuggestion.location_attrs(%{point | kind: "city"}, :place)
    assert %{"lat" => nil} = PlaceSuggestion.location_attrs(%{point | lat: 91}, :place)
  end

  test "full-name search uses country restrictions and retains useful result metadata" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.request_path == "/v1/geocode/search"
      assert conn.query_params["filter"] == "countrycode:fr,de"
      assert conn.query_params["bias"] == "proximity:2.33,48.86"
      assert conn.query_params["text"] == "Эйфелева башня"

      Req.Test.json(conn, %{
        "results" => [
          %{
            "name" => "Эйфелева башня",
            "formatted" => "Эйфелева башня, Paris",
            "address_line2" => "Paris, France",
            "category" => "tourism.sights.tower",
            "place_id" => "tower",
            "rank" => %{"importance" => 0.62},
            "distance" => 1000
          }
        ]
      })
    end)

    assert {:ok, [result]} =
             Places.search_places("Эйфелева башня",
               language: "ru",
               bias: {48.86, 2.33},
               country_codes: ["FR", "fr", "DE", "bad|filter", nil]
             )

    assert result.address_details == "Paris, France"
    assert result.category == "tourism.sights.tower"
    assert result.importance == 0.62
    assert result.distance == 1000
  end

  test "ranking promotes local landmarks, keeps distinct entities, and deduplicates provider IDs" do
    pharmacy = %PlaceSuggestion{
      name: "Louvre Rivoli",
      address: "Paris",
      provider_id: "pharmacy",
      importance: 0.0001,
      distance: 500
    }

    museum = %PlaceSuggestion{
      name: "Лувр",
      address: "Paris",
      provider_id: "museum",
      importance: 0.7,
      distance: 1200
    }

    palace = %{museum | provider_id: "palace", importance: 0.55}

    restaurant = %{
      museum
      | name: "Louv'erture",
        provider_id: "restaurant",
        importance: 0.00005,
        distance: 16_000
    }

    distant = %{museum | provider_id: "abroad", importance: 1.0, distance: 500_000}

    assert [^museum, ^palace, ^restaurant, ^pharmacy, ^distant] =
             PlaceSuggestion.merge([museum, palace, restaurant], [pharmacy, museum, distant])

    assert PlaceSuggestion.key(museum) != PlaceSuggestion.key(palace)

    assert PlaceSuggestion.key(museum) ==
             PlaceSuggestion.key(%{museum | address: "New display address"})
  end

  test "city-qualified refinement preserves the original exact query" do
    owner = self()

    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      send(owner, {:request, conn.request_path, conn.query_params["text"]})
      name = if conn.query_params["lang"] == "en", do: "Don Quijote", else: "ドン・キホーテ"
      Req.Test.json(conn, %{"results" => [%{"name" => name, "formatted" => "Osaka, Japan"}]})
    end)

    assert {:ok, [%PlaceSuggestion{name: "Don Quijote"}]} =
             Places.search_places("Don Quijote Dotonbori",
               language: "ru",
               country_codes: ["JP"],
               city: "Osaka"
             )

    assert_receive {:request, "/v1/geocode/search", "Don Quijote Dotonbori"}
    assert_receive {:request, "/v1/geocode/autocomplete", "Don Quijote Dotonbori, Osaka"}
  end

  test "unreadable results retry in English without joining different place identities" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      name =
        if conn.query_params["lang"] == "en",
          do: "Universal Studios Japan",
          else: "ユニバーサル・スタジオ・ジャパン"

      id = if conn.query_params["lang"] == "en", do: "english-id", else: "native-id"

      Req.Test.json(conn, %{
        "results" => [
          %{
            "country_code" => "jp",
            "name" => name,
            "place_id" => id,
            "category" => "entertainment.theme_park",
            "formatted" => "Osaka, Japan"
          }
        ]
      })
    end)

    assert {:ok, [%{name: "Universal Studios Japan", provider_id: "english-id"}]} =
             Places.suggest_places("Universal Studios Japan", language: "ru")
  end

  test "empty exact matches try city-qualified full search" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      rows =
        if conn.request_path == "/v1/geocode/search" &&
             conn.query_params["text"] == "Museum, City" do
          [%{"name" => "Museum", "formatted" => "City", "rank" => %{"confidence" => 1}}]
        else
          []
        end

      Req.Test.json(conn, %{"results" => rows})
    end)

    assert {:ok, [%{name: "Museum"}]} = Places.search_places("Museum", city: "City")
  end

  test "a landmark sharing an administrative name gets city-qualified full search" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.request_path == "/v1/geocode/search"

      kind = if conn.query_params["text"] == "Burj Khalifa", do: "suburb", else: "amenity"

      Req.Test.json(conn, %{
        "results" => [
          %{
            "name" => "Burj Khalifa",
            "formatted" => "Burj Khalifa, Dubai",
            "result_type" => kind,
            "rank" => %{"confidence" => 1}
          }
        ]
      })
    end)

    assert {:ok, [%{name: "Burj Khalifa", kind: "amenity"}]} =
             Places.search_places("Burj Khalifa", city: "Dubai", country_codes: ["AE"])
  end

  test "a failed English fallback retains the usable original response" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      if conn.query_params["lang"] == "en" do
        Plug.Conn.send_resp(conn, 503, "Unavailable")
      else
        Req.Test.json(conn, %{
          "results" => [
            %{"name" => "Tokyo Tower", "formatted" => "東京, Japan"}
          ]
        })
      end
    end)

    assert {:ok, [%{name: "Tokyo Tower"}]} = Places.suggest_places("Tokyo Tower", language: "ru")
  end

  test "full place search includes named street landmarks and excludes administrative areas" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      refute conn.query_params["type"]

      Req.Test.json(conn, %{
        "results" => [
          %{"name" => "Shibuya", "formatted" => "Tokyo", "result_type" => "city"},
          %{
            "address_line1" => "Shibuya Crossing",
            "formatted" => "Shibuya Crossing, Tokyo",
            "result_type" => "street"
          }
        ]
      })
    end)

    assert {:ok, [%{name: "Shibuya Crossing", kind: "street"}]} =
             Places.search_places("Shibuya Crossing")
  end

  test "a weaker full-query result cannot replace a confident prefix match" do
    correct = %PlaceSuggestion{
      name: "Don Quijote",
      address: "Tonbori River Walk",
      provider_id: "correct",
      confidence: 1.0,
      importance: 0.000057
    }

    other_branch = %{correct | address: "Kita Ward", provider_id: "other", importance: 0.000061}
    weak_duplicate = %{correct | confidence: 0.0}

    irrelevant = %{
      correct
      | name: "DON",
        provider_id: "irrelevant",
        confidence: 0.0,
        importance: 0.00006
    }

    assert [^correct, ^other_branch, ^irrelevant] =
             PlaceSuggestion.merge([irrelevant, weak_duplicate], [correct, other_branch])
  end

  test "address suggestions reject conflicting parsed postcodes and house numbers" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["lang"] == "ru"
      assert conn.query_params["text"] == "7-13 Souemoncho, Osaka, 542-0084, Япония"

      Req.Test.json(conn, %{
        "query" => %{"parsed" => %{"postcode" => "542-0084"}},
        "results" => [
          %{"formatted" => "Wrong postcode", "housenumber" => "7-13", "postcode" => "541-0053"},
          %{"formatted" => "Wrong house", "housenumber" => "2-13-3", "postcode" => "542-0084"},
          %{"formatted" => "Different block", "housenumber" => "71-3", "postcode" => "542-0084"},
          %{"formatted" => "Unconfirmed house", "postcode" => "542-0084"},
          %{
            "formatted" => "7-13 Soemoncho, Osaka, Japan",
            "housenumber" => "7-13",
            "postcode" => "542-0084"
          }
        ]
      })
    end)

    assert {:ok, [%{address: "7-13 Soemoncho, Osaka, Japan"}]} =
             Places.suggest_addresses("7-13 Souemoncho, Osaka, 542-0084, Япония",
               language: "ru",
               country_codes: ["JP"],
               city: "Osaka"
             )
  end

  test "dropdown addresses retain readable components while preserving the original value" do
    address = "北辰橋筋, Kita Ward, Osaka, 530-0034, Japan"
    assert PlaceSuggestion.readable_address(address, "ru") == "Kita Ward, Osaka, 530-0034, Japan"
    assert PlaceSuggestion.readable_address("Париж, Франция", "ru") == "Париж, Франция"

    assert PlaceSuggestion.readable_address("Đường Lê Lợi, Quận 1, Hồ Chí Minh, Việt Nam", "ru") ==
             "Đường Lê Lợi, Quận 1, Hồ Chí Minh, Việt Nam"
  end

  test "a landmark remains ahead of confident matches for nearby businesses" do
    landmark = %PlaceSuggestion{
      name: "Burj Khalifa",
      address: "Dubai",
      provider_id: "tower",
      importance: 0.65,
      confidence: 0.0
    }

    business = %{
      landmark
      | name: "CÉ LA VI Dubai",
        provider_id: "cafe",
        importance: 0.000074,
        confidence: 1.0
    }

    assert [^landmark, ^business] = PlaceSuggestion.merge([business], [landmark])
  end

  test "English fallback depends on returned text across scripts and countries" do
    for {native, translated, city, country} <- [
          {"东方明珠", "Oriental Pearl Tower", "Shanghai", "CN"},
          {"พระบรมมหาราชวัง", "Grand Palace", "Bangkok", "TH"},
          {"برج خليفة", "Burj Khalifa", "Dubai", "AE"}
        ] do
      Req.Test.stub(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)
        name = if conn.query_params["lang"] == "en", do: translated, else: native
        assert conn.query_params["text"] == translated

        Req.Test.json(conn, %{
          "results" => [%{"name" => name, "formatted" => "#{city}, #{country}"}]
        })
      end)

      assert {:ok, [%{name: ^translated, language: "en"}]} =
               Places.suggest_places(translated,
                 language: "ru",
                 city: city,
                 country_codes: [country]
               )
    end
  end

  test "readable Vietnamese names retain their accents without an extra language lookup" do
    Req.Test.expect(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["lang"] == "ru"

      Req.Test.json(conn, %{
        "results" => [%{"name" => "Chợ Bến Thành", "formatted" => "Hồ Chí Minh, Việt Nam"}]
      })
    end)

    assert {:ok, [%{name: "Chợ Bến Thành", language: "ru"}]} =
             Places.suggest_places("Ben Thanh Market",
               language: "ru",
               city: "Ho Chi Minh City",
               country_codes: ["VN"]
             )
  end

  test "duplicate names at an identical point are collapsed and nearby places stay distinct" do
    park = %PlaceSuggestion{
      name: "Universal Studios Japan",
      address: "Osaka",
      provider_id: "node",
      lat: 34.66,
      lon: 135.43,
      kind: "amenity",
      confidence: 1.0
    }

    duplicate = %{park | provider_id: "boundary"}
    nearby = %{park | provider_id: "other", lat: 34.660001}
    assert [^park, ^nearby] = PlaceSuggestion.merge([park, duplicate, nearby], [])
  end

  test "missing or malformed optional rank data does not break search" do
    Req.Test.stub(
      __MODULE__,
      &Req.Test.json(&1, %{
        "results" => [%{"name" => "Paris", "formatted" => "Paris", "rank" => "invalid"}]
      })
    )

    assert {:ok, [%PlaceSuggestion{importance: nil}]} = Places.search_places("Paris")
  end

  test "place search does not turn unnamed fallback addresses into activities" do
    Req.Test.stub(
      __MODULE__,
      &Req.Test.json(&1, %{
        "results" => [
          %{
            "name" => "Garden",
            "formatted" => "Garden, Paris",
            "place_id" => "garden",
            "category" => "leisure.park"
          },
          %{
            "address_line1" => "1 Rue Luxembourg",
            "formatted" => "1 Rue Luxembourg, France",
            "result_type" => "building"
          }
        ]
      })
    )

    assert {:ok, [%PlaceSuggestion{name: "Garden"}]} = Places.search_places("Luxembourg Gardens")
  end

  test "global admission limits account for both query volume and a daily budget" do
    {:ok, limiter} =
      start_supervised({RequestLimiter, name: nil, requests_per_second: 2, daily_budget: 2})

    assert RequestLimiter.allow?(limiter)
    assert RequestLimiter.allow?(limiter)
    refute RequestLimiter.allow?(limiter)
  end

  test "selected place details use an exact ID and preserve useful data when Wikipedia fails" do
    previous = Application.get_env(:hamster_travel, :wikipedia_req_options)
    Application.put_env(:hamster_travel, :wikipedia_req_options, plug: {Req.Test, __MODULE__})

    on_exit(fn ->
      Application.put_env(:hamster_travel, :wikipedia_req_options, previous || [])
    end)

    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      if conn.host == "api.geoapify.com" do
        assert conn.request_path == "/v2/place-details"
        assert conn.query_params["id"] == "museum-1"
        assert conn.query_params["features"] == "details"
        assert conn.query_params["lang"] == "ru"

        Req.Test.json(conn, %{
          "features" => [
            %{
              "properties" => %{
                "feature_type" => "details",
                "website" => "https://www.louvre.fr/",
                "opening_hours" => "Mo 09:00-18:00",
                "wiki_and_media" => %{"wikipedia" => "ru:Лувр"}
              }
            }
          ]
        })
      else
        assert conn.host == "ru.wikipedia.org"
        Plug.Conn.send_resp(conn, 503, "Unavailable")
      end
    end)

    suggestion = %PlaceSuggestion{name: "Лувр", address: "Paris", provider_id: "museum-1"}
    assert {:ok, details} = Places.place_details(suggestion, language: "ru")
    assert details.website == "https://www.louvre.fr/"
    assert details.opening_hours == "Mo 09:00-18:00"
    assert is_nil(details.introduction)
  end

  test "details discard unsafe websites and unrequested surrounding features" do
    Req.Test.stub(__MODULE__, fn conn ->
      Req.Test.json(conn, %{
        "features" => [
          %{
            "properties" => %{"feature_type" => "building", "website" => "https://wrong.example"}
          },
          %{"properties" => %{"feature_type" => "details", "website" => "javascript:alert(1)"}}
        ]
      })
    end)

    suggestion = %PlaceSuggestion{name: "Museum", address: "Paris", provider_id: "museum-1"}
    assert {:ok, %{website: nil, introduction: nil}} = Places.place_details(suggestion)
    assert {:error, :invalid_query} = Places.place_details(%{suggestion | provider_id: nil})
  end

  test "details prefer the requested name, then English, then the native name" do
    suggestion = %PlaceSuggestion{name: "ユニバーサル・スタジオ・ジャパン", address: "Osaka", provider_id: "park"}

    for {language, names, expected} <- [
          {"ru", %{"ru" => "Парк", "en" => "Universal Studios Japan"}, "Парк"},
          {"ru", %{"ru" => " ", "en" => "Universal Studios Japan"}, "Universal Studios Japan"},
          {"en", %{"en" => "Universal Studios Japan"}, "Universal Studios Japan"},
          {"ru", nil, "ユニバーサル・スタジオ・ジャパン"}
        ] do
      Req.Test.stub(__MODULE__, fn conn ->
        assert conn.request_path == "/v2/place-details"

        Req.Test.json(conn, %{
          "features" => [
            %{
              "properties" => %{
                "feature_type" => "details",
                "name" => suggestion.name,
                "name_international" => names
              }
            }
          ]
        })
      end)

      assert {:ok, %{name: ^expected}} = Places.place_details(suggestion, language: language)
    end
  end

  test "names using Latin or the current language script remain readable" do
    refute PlaceSuggestion.needs_name_fallback?("Лувр", "ru")
    refute PlaceSuggestion.needs_name_fallback?("Musée d’Orsay", "ru")
    refute PlaceSuggestion.needs_name_fallback?("Universal Studios Japan", "en")
    assert PlaceSuggestion.needs_name_fallback?("ユニバーサル・スタジオ・ジャパン", "ru")
    assert PlaceSuggestion.needs_name_fallback?("東京 Disneyland", "en")
  end

  test "details handle rate limiting, unavailable credentials, and malformed responses" do
    suggestion = %PlaceSuggestion{name: "Museum", address: "Paris", provider_id: "museum-1"}

    for {status, error} <- [{429, :rate_limited}, {403, :unavailable}, {500, :provider_error}] do
      Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, status, "Error"))
      assert {:error, ^error} = Places.place_details(suggestion)
    end

    Req.Test.stub(__MODULE__, &Req.Test.json(&1, %{"features" => "bad"}))
    assert {:error, :provider_error} = Places.place_details(suggestion)
  end
end
