defmodule HamsterTravel.PlacesTest do
  use ExUnit.Case, async: false

  alias HamsterTravel.Places
  alias HamsterTravel.Places.{GeoapifySearch, PlaceSuggestion}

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

  test "map point details supply a full address and verified place information" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.request_path == "/v2/place-details"
      assert conn.query_params["lat"] == "48.86"
      assert conn.query_params["lon"] == "2.33"
      refute conn.query_params["id"]

      Req.Test.json(conn, %{
        "features" => [
          %{
            "properties" => %{
              "feature_type" => "details",
              "name" => "Лувр",
              "name_international" => %{"en" => "Louvre"},
              "place_id" => "museum-point",
              "formatted" => "Rue de Rivoli, Paris, France",
              "website" => "https://www.louvre.fr/",
              "opening_hours" => "Mo 09:00-18:00"
            }
          }
        ]
      })
    end)

    assert {:ok, details} =
             Places.map_place_details(%{name: "Louvre", lat: 48.86, lon: 2.33}, language: "ru")

    assert details.address == "Rue de Rivoli, Paris, France"
    assert details.provider_id == "museum-point"
    assert details.website == "https://www.louvre.fr/"
    assert details.opening_hours == "Mo 09:00-18:00"
  end

  test "map addresses fall back to reverse geocoding while unrelated business details are discarded" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      if conn.request_path == "/v2/place-details" do
        Req.Test.json(conn, %{
          "features" => [
            %{
              "properties" => %{
                "feature_type" => "details",
                "name" => "Nearby cafe",
                "formatted" => "Wrong cafe address",
                "place_id" => "wrong",
                "website" => "https://wrong.example/",
                "opening_hours" => "24/7"
              }
            }
          ]
        })
      else
        assert conn.request_path == "/v1/geocode/reverse"
        assert conn.query_params["limit"] == "1"
        Req.Test.json(conn, %{"results" => [%{"formatted" => "1 Museum Road, Paris, France"}]})
      end
    end)

    assert {:ok, details} = Places.map_place_details(%{name: "Louvre", lat: 48.86, lon: 2.33})
    assert details.address == "1 Museum Road, Paris, France"
    assert details.website == nil
    assert details.opening_hours == nil
    assert details.provider_id == nil
  end

  test "map lookups reject malformed points and report provider failure" do
    for point <- [%{}, %{name: "Louvre", lat: 100, lon: 2}, %{lat: 48, lon: 2}] do
      assert {:error, :invalid_query} = Places.map_place_details(point)
    end

    Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, 503, "Unavailable"))

    assert {:error, :provider_error} =
             Places.map_place_details(%{name: "Louvre", lat: 48.86, lon: 2.33})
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
      assert Enum.map(hotels, & &1.name) == ["Hilton Tokyo"]
      assert {:ok, [%{name: "Cafe Hilton"}]} = apply(Places, operation, ["Hilton", []])
    end
  end

  test "airport codes return whole airports and exclude terminals before limiting results" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case conn.request_path do
        "/v2/place-details" ->
          categories =
            if String.starts_with?(conn.query_params["id"], "airport-regression-facility-"),
              do: ["airport", "airport.international", "wheelchair.yes"],
              else: ["airport.terminal", "building", "building.transportation"]

          Req.Test.json(conn, %{
            "features" => [
              %{
                "properties" => %{
                  "feature_type" => "details",
                  "categories" => categories,
                  "airport" => %{
                    "iata" =>
                      String.replace_prefix(
                        conn.query_params["id"],
                        "airport-regression-facility-",
                        ""
                      ),
                    "icao" => "EDDB"
                  }
                }
              }
            ]
          })

        _ ->
          assert conn.query_params["text"] in ["BER airport", "FRA airport", "EDDB airport"]
          refute conn.query_params["filter"]
          assert conn.query_params["bias"] == "countrycode:none"

          rows =
            Enum.map(
              [
                "Frankfurt Airport",
                "Terminal 1 Flugsteig B",
                "Terminal 1 Flugsteig A-Plus",
                "Lufthansa FirstClass Terminal",
                "222;223"
              ],
              fn name ->
                %{
                  "name" => name,
                  "formatted" => "Airport street",
                  "place_id" =>
                    if(name == "Frankfurt Airport",
                      do:
                        "airport-regression-facility-" <>
                          hd(String.split(conn.query_params["text"])),
                      else: name
                    ),
                  "result_type" => "amenity",
                  "lat" => 50.03,
                  "lon" => 8.57
                }
              end
            )

          Req.Test.json(conn, %{
            "results" =>
              rows ++
                [
                  %{
                    "name" => "Airport Cafe",
                    "formatted" => "Cafe street",
                    "category" => "catering.cafe"
                  },
                  %{
                    "name" => "Terminal with parent tag",
                    "formatted" => "Airport street",
                    "category" => "airport;airport.terminal"
                  },
                  %{
                    "name" => "Gate 222",
                    "formatted" => "Airport street",
                    "category" => "airport.gate"
                  }
                ]
          })
      end
    end)

    for code <- ["ber", "fra", "FRA", "EDDB"],
        language <- ["en", "ru"],
        operation <- [:suggest_places, :search_places] do
      assert {:ok, [%{name: "Frankfurt Airport"}]} =
               apply(Places, operation, [
                 code,
                 [
                   purpose: :airport,
                   language: language,
                   country_codes: ["JP"],
                   bias: {35, 139},
                   city: "Tokyo"
                 ]
               ])
    end
  end

  test "airport name searches load verified codes for already categorized airports" do
    id = "named-airport-#{System.unique_integer([:positive])}"

    Req.Test.stub(__MODULE__, fn conn ->
      case conn.request_path do
        "/v2/place-details" ->
          Req.Test.json(conn, %{
            "features" => [
              %{
                "properties" => %{
                  "feature_type" => "details",
                  "categories" => ["airport", "airport.international"],
                  "airport" => %{"iata" => "BER", "icao" => "EDDB"}
                }
              }
            ]
          })

        _ ->
          Req.Test.json(conn, %{
            "results" => [
              %{
                "name" => "Berlin Brandenburg Airport",
                "formatted" => "Berlin",
                "place_id" => id,
                "category" => "airport.international",
                "rank" => %{"confidence" => 1}
              }
            ]
          })
      end
    end)

    assert {:ok, [airport]} = Places.search_places("Berlin Brandenburg", purpose: :airport)
    assert PlaceSuggestion.selected_name(airport, :airport) == "BER — Berlin Brandenburg Airport"
  end

  test "selected airport names prefer IATA, retain existing prefixes, and preserve uncoded or other places" do
    airport = %PlaceSuggestion{
      name: "Frankfurt Airport",
      address: "Frankfurt",
      airport_codes: ["EDDF", "FRA"]
    }

    assert PlaceSuggestion.selected_name(airport, :airport) == "FRA — Frankfurt Airport"

    assert PlaceSuggestion.selected_name(%{airport | airport_codes: ["EDDF"]}, :airport) ==
             "EDDF — Frankfurt Airport"

    assert PlaceSuggestion.selected_name(%{airport | name: "FRA — Frankfurt Airport"}, :airport) ==
             "FRA — Frankfurt Airport"

    assert PlaceSuggestion.selected_name(%{airport | airport_codes: []}, :airport) ==
             "Frankfurt Airport"

    assert PlaceSuggestion.selected_name(airport, :train_station) == "Frankfurt Airport"
  end

  test "verified IATA and ICAO matches stop enrichment and reuse cached verification" do
    owner = self()

    for {query, metadata} <- [
          {"fra", %{"airport" => %{"iata" => "fra", "icao" => "EDDF"}}},
          {"eddf", %{"datasource" => %{"raw" => %{"iata" => "FRA", "icao" => "eddf"}}}}
        ] do
      id = "exact-code-#{System.unique_integer([:positive])}"

      Req.Test.stub(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)

        case conn.request_path do
          "/v2/place-details" ->
            assert conn.query_params["id"] == id
            send(owner, {:verified_airport, id})

            properties =
              Map.merge(metadata, %{
                "feature_type" => "details",
                "categories" => ["airport", "airport.international"]
              })

            Req.Test.json(conn, %{"features" => [%{"properties" => properties}]})

          path ->
            assert path == "/v1/geocode/autocomplete"
            assert conn.query_params["text"] == String.upcase(query) <> " airport"

            Req.Test.json(conn, %{
              "results" => [
                %{
                  "name" => "Frankfurt Airport",
                  "formatted" => "Frankfurt",
                  "place_id" => id,
                  "rank" => %{"confidence" => 0},
                  "result_type" => "amenity"
                },
                %{
                  "name" => "Terminal 222;223",
                  "formatted" => "Frankfurt",
                  "place_id" => "unnecessary-terminal"
                }
              ]
            })
        end
      end)

      for language <- ["en", "ru"], operation <- [:suggest_places, :search_places] do
        assert {:ok, [airport]} =
                 apply(Places, operation, [query, [purpose: :airport, language: language]])

        assert airport.name == "Frankfurt Airport"
        assert String.upcase(query) in airport.airport_codes
      end

      assert_receive {:verified_airport, ^id}
      refute_receive {:verified_airport, ^id}
    end
  end

  test "exact-code lookup passes a different airport and terminal before verifying the matching airport" do
    owner = self()
    prefix = "verify-code-#{System.unique_integer([:positive])}"
    ids = Enum.map(~w(other terminal exact unused), &(prefix <> &1))
    [other, terminal, exact, unused] = ids

    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case conn.request_path do
        "/v2/place-details" ->
          id = conn.query_params["id"]
          refute id == unused
          send(owner, {:classified_airport, id})

          {category, iata} =
            case id do
              ^other -> {"airport.international", "FRB"}
              ^terminal -> {"airport.terminal", "FRA"}
              ^exact -> {"airport.international", "FRA"}
            end

          Req.Test.json(conn, %{
            "features" => [
              %{
                "properties" => %{
                  "feature_type" => "details",
                  "categories" => [category],
                  "airport" => %{"iata" => iata}
                }
              }
            ]
          })

        _ ->
          Req.Test.json(conn, %{
            "results" =>
              Enum.map(ids, fn id ->
                %{
                  "name" => id,
                  "formatted" => "Address",
                  "place_id" => id,
                  "category" => if(id == other, do: "airport.international"),
                  "rank" => %{"confidence" => 1}
                }
              end)
          })
      end
    end)

    assert {:ok, [%{provider_id: ^exact}]} = Places.search_places("FRA", purpose: :airport)
    assert_receive {:classified_airport, ^other}
    assert_receive {:classified_airport, ^terminal}
    assert_receive {:classified_airport, ^exact}
    refute_receive {:classified_airport, _}
  end

  test "station search retains its mode category and classifies uncategorized stations" do
    Req.Test.stub(__MODULE__, fn conn ->
      case conn.request_path do
        "/v2/place-details" ->
          Req.Test.json(conn, %{
            "features" => [
              %{
                "properties" => %{
                  "feature_type" => "details",
                  "categories" => ["public_transport.train"]
                }
              }
            ]
          })

        _ ->
          Req.Test.json(conn, %{
            "results" => [
              %{
                "name" => "Main station",
                "formatted" => "Street 1",
                "place_id" => "station-purpose-test",
                "result_type" => "amenity"
              },
              %{
                "name" => "Main station cafe",
                "formatted" => "Street 1",
                "category" => "catering.cafe",
                "result_type" => "amenity"
              }
            ]
          })
      end
    end)

    assert {:ok, [%{name: "Main station"}]} =
             Places.search_places("Main station", purpose: :train_station)

    assert {:ok, []} = Places.search_places("Main station", purpose: :bus_station)
    assert {:ok, []} = Places.search_places("Main station", purpose: :ferry_terminal)
  end

  test "station searches start with city-qualified autocomplete in both languages" do
    for {purpose, category} <- [
          train_station: "public_transport.train",
          bus_station: "public_transport.bus",
          ferry_terminal: "public_transport.ferry"
        ] do
      Req.Test.stub(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)

        assert conn.query_params["text"] in [
                 "Main terminal, Paris",
                 "Paris Main terminal, Paris"
               ]

        assert conn.request_path == "/v1/geocode/autocomplete"
        assert conn.query_params["filter"] == "countrycode:fr"
        assert conn.query_params["lang"] in ["en", "ru"]

        Req.Test.json(conn, %{
          "results" => [
            %{
              "name" => "Main terminal",
              "formatted" => "Terminal street",
              "category" => category,
              "rank" => %{"confidence" => 1},
              "result_type" => "amenity"
            }
          ]
        })
      end)

      for language <- ["en", "ru"], query <- ["Main terminal", "Paris Main terminal"] do
        assert {:ok, [%{name: "Main terminal"}]} =
                 Places.search_places(query,
                   purpose: purpose,
                   city: "Paris",
                   country_codes: ["FR"],
                   language: language
                 )
      end
    end
  end

  test "transport tags classify rail, bus and maritime places with accessibility-only categories" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case conn.request_path do
        "/v2/place-details" ->
          raw =
            case conn.query_params["id"] do
              "railway_station" -> %{"railway" => "station"}
              "harbour" -> %{"harbour" => "yes"}
              "marina" -> %{"leisure" => "marina"}
              amenity -> %{"amenity" => amenity}
            end

          Req.Test.json(conn, %{
            "features" => [
              %{
                "properties" => %{
                  "feature_type" => "details",
                  "categories" => ["wheelchair", "wheelchair.yes"],
                  "datasource" => %{"raw" => raw}
                }
              }
            ]
          })

        _ ->
          Req.Test.json(conn, %{
            "results" =>
              Enum.map(
                ~w(bus_station ferry_terminal railway_station harbour marina bicycle_rental),
                fn tag ->
                  %{
                    "name" => tag,
                    "formatted" => "Terminal street",
                    "place_id" => tag,
                    "result_type" => "amenity"
                  }
                end
              ) ++
                [
                  %{
                    "name" => "Harbour pier",
                    "formatted" => "Harbour",
                    "category" => "man_made.pier",
                    "result_type" => "amenity"
                  }
                ]
          })
      end
    end)

    assert {:ok, [%{name: "bus_station"}]} =
             Places.search_places("Terminal", purpose: :bus_station)

    assert {:ok, [%{name: "railway_station"}]} =
             Places.search_places("Terminal", purpose: :train_station)

    assert {:ok,
            [
              %{name: "ferry_terminal"},
              %{name: "harbour"},
              %{name: "marina"},
              %{name: "Harbour pier"}
            ]} =
             Places.search_places("Terminal", purpose: :ferry_terminal)
  end

  test "station searches retain uncategorized venues after details and exclude unrelated categorized places" do
    venue_id = "uncategorized-transport-#{System.unique_integer([:positive])}"

    Req.Test.stub(__MODULE__, fn conn ->
      if conn.request_path == "/v2/place-details" do
        Req.Test.json(conn, %{"features" => [%{"properties" => %{"feature_type" => "details"}}]})
      else
        Req.Test.json(conn, %{
          "results" => [
            %{
              "name" => "Main transport hub",
              "formatted" => "City",
              "place_id" => venue_id,
              "result_type" => "amenity"
            },
            %{"name" => "Hub cafe", "category" => "catering.cafe", "result_type" => "amenity"},
            %{
              "name" => "Hub hotel",
              "category" => "accommodation.hotel",
              "result_type" => "amenity"
            }
          ]
        })
      end
    end)

    for purpose <- [:train_station, :bus_station, :ferry_terminal] do
      assert {:ok, [%{name: "Main transport hub"}]} =
               Places.search_places("Main transport hub", purpose: purpose)
    end

    assert {:ok, []} = Places.search_places("Main transport hub", purpose: :airport)
  end

  test "place, hotel, and station details overlap with bounded concurrency and retain provider order" do
    owner = self()

    for {purpose, category} <- [
          activity: "tourism.attraction",
          accommodation: "accommodation.hotel",
          train_station: "public_transport.train"
        ] do
      prefix = "parallel-#{purpose}-#{System.unique_integer([:positive])}"
      ids = Enum.map(1..6, &"#{prefix}-#{&1}")
      failed = List.last(ids)

      Req.Test.stub(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)

        if conn.request_path == "/v2/place-details" do
          id = conn.query_params["id"]
          send(owner, {:detail_started, id, self()})
          receive do: (:release_detail -> :ok)

          if id == failed do
            Plug.Conn.send_resp(conn, 503, "Unavailable")
          else
            Req.Test.json(conn, %{
              "features" => [
                %{"properties" => %{"feature_type" => "details", "categories" => [category]}}
              ]
            })
          end
        else
          Req.Test.json(conn, %{
            "results" =>
              Enum.map(ids, fn id ->
                %{
                  "name" => "Parallel candidates #{id}",
                  "formatted" => "Address",
                  "place_id" => id
                }
              end)
          })
        end
      end)

      search =
        Task.async(fn -> Places.suggest_places("Parallel candidates", purpose: purpose) end)

      for _wave <- 1..2 do
        workers =
          for _ <- 1..3 do
            assert_receive {:detail_started, _id, worker}
            worker
          end

        refute_receive {:detail_started, _, _}
        workers |> Enum.reverse() |> Enum.each(&send(&1, :release_detail))
      end

      assert {:ok, results} = Task.await(search)
      assert Enum.map(results, & &1.provider_id) == Enum.take(ids, 5)
    end
  end

  test "canceling a search terminates its in-flight detail requests" do
    owner = self()
    prefix = "cancel-details-#{System.unique_integer([:positive])}"

    Req.Test.stub(__MODULE__, fn conn ->
      if conn.request_path == "/v2/place-details" do
        send(owner, {:detail_worker, self()})
        receive do: (:release_detail -> Req.Test.json(conn, %{"features" => []}))
      else
        Req.Test.json(conn, %{
          "results" =>
            Enum.map(1..6, fn index ->
              %{
                "name" => "Candidate #{index}",
                "formatted" => "Address",
                "place_id" => "#{prefix}-#{index}"
              }
            end)
        })
      end
    end)

    search = Task.async(fn -> Places.suggest_places("Canceled candidates") end)

    refs =
      for _ <- 1..3 do
        assert_receive {:detail_worker, pid}
        Process.monitor(pid)
      end

    Task.shutdown(search, :brutal_kill)

    for ref <- refs, do: assert_receive({:DOWN, ^ref, :process, _, _})
    refute_receive {:detail_worker, _}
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

    assert {:ok, [%{name: "Shibuya Crossing"}]} = Places.suggest_places("Shibuya Crossing")
    assert_receive {:classification, ^hotel_id}
    assert_receive {:classification, ^landmark_id}
    assert {:ok, [%{name: "Shibuya Crossing"}]} = Places.search_places("Shibuya Crossing")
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

    assert {:ok, [%{name: "Pokemon Cafe"}]} = Places.suggest_places("Pokemon Cafe")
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

  test "hotel name confidence keeps an uncategorized match ahead of categorized alternatives in the top five" do
    correct = %PlaceSuggestion{
      name: "Hotel Grand Bach Kyoto",
      address: "Kyoto, Japan",
      provider_id: "grand-bach-kyoto",
      category: "",
      confidence: 0.8,
      distance: 75
    }

    unrelated =
      for index <- 1..6 do
        %PlaceSuggestion{
          name: "Other Grand Hotel #{index}",
          address: "Japan",
          provider_id: "other-grand-#{index}",
          category: "accommodation.hotel",
          confidence: 0.0,
          importance: 0.9,
          distance: 65_000
        }
      end

    assert [^correct | alternatives] = PlaceSuggestion.merge(unrelated, [correct], :accommodation)
    assert length(alternatives) == 4

    weaker = %{hd(unrelated) | confidence: 0.7, distance: 50}
    assert [^correct, ^weaker] = PlaceSuggestion.merge([weaker], [correct], :accommodation)
  end

  test "hotel category completeness breaks ties after name confidence and locality" do
    hotel = %PlaceSuggestion{
      name: "Family Hotel",
      address: "Kyoto, Japan",
      provider_id: "categorized-hotel",
      category: "accommodation.hotel",
      confidence: 0.9,
      distance: 100
    }

    unknown = %{hotel | category: nil, provider_id: "uncategorized-hotel"}
    assert [^hotel, ^unknown] = PlaceSuggestion.merge([unknown], [hotel], :accommodation)

    distant = %{hotel | distance: 100_000}
    assert [^unknown, ^distant] = PlaceSuggestion.merge([distant], [unknown], :accommodation)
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
            "name" => "Luxembourg Gardens",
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

    assert {:ok, [%PlaceSuggestion{name: "Luxembourg Gardens"}]} =
             Places.search_places("Luxembourg Gardens")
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

  test "a simplified hotel name recovers an empty search and stops after a strong match" do
    caller = self()

    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      text = conn.query_params["text"]
      send(caller, {:hotel_query, text})
      assert conn.query_params["filter"] == "countrycode:jp"

      rows =
        if text == "Suminoyu, Yamanouchi" do
          [
            %{
              "name" => "Onyado Suminoyu",
              "formatted" => "Yamanouchi, Japan",
              "category" => "accommodation.hotel",
              "rank" => %{"confidence" => 1}
            }
          ]
        else
          []
        end

      Req.Test.json(conn, %{"results" => rows})
    end)

    assert {:ok, [%{name: "Onyado Suminoyu"}]} =
             Places.search_places("Suminoyu Ryokan (Shibu Onsen)",
               purpose: :accommodation,
               city: "Yamanouchi",
               country_codes: ["JP"]
             )

    assert_received {:hotel_query, "Suminoyu Ryokan (Shibu Onsen)"}
    assert_received {:hotel_query, "Suminoyu Ryokan (Shibu Onsen), Yamanouchi"}
    assert_received {:hotel_query, "Suminoyu, Yamanouchi"}
    refute_received {:hotel_query, _}
  end

  test "details aliases preserve a translated landmark returned with a different name" do
    id = "translated-landmark-#{System.unique_integer([:positive])}"

    Req.Test.stub(__MODULE__, fn conn ->
      if conn.request_path == "/v2/place-details" do
        Req.Test.json(conn, %{
          "features" => [
            %{
              "properties" => %{
                "feature_type" => "details",
                "categories" => ["tourism.attraction"],
                "datasource" => %{"raw" => %{"name:pt" => "Cristo Redentor"}}
              }
            }
          ]
        })
      else
        Req.Test.json(conn, %{
          "results" => [
            %{
              "name" => "Christ the Redeemer",
              "formatted" => "Rio de Janeiro, Brazil",
              "place_id" => id,
              "category" => "tourism.attraction",
              "rank" => %{"confidence" => 1}
            }
          ]
        })
      end
    end)

    assert {:ok, [landmark]} = Places.suggest_places("Cristo Redentor", language: "en")
    assert landmark.name == "Christ the Redeemer"
    assert "Cristo Redentor" in landmark.aliases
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
