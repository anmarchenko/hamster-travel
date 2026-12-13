defmodule HamsterTravel.Places.WikipediaTest do
  use ExUnit.Case, async: false

  alias HamsterTravel.Places.{PlaceDetails, Wikipedia}

  setup do
    previous = Application.get_env(:hamster_travel, :wikipedia_req_options)
    Application.put_env(:hamster_travel, :wikipedia_req_options, plug: {Req.Test, __MODULE__})

    on_exit(fn ->
      Application.put_env(:hamster_travel, :wikipedia_req_options, previous || [])
    end)

    :ok
  end

  test "uses the linked article in the requested language and encodes its source URL" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.host == "ru.wikipedia.org"
      assert conn.query_params["titles"] == "Лувр"
      assert conn.query_params["exintro"] == "1"
      assert conn.query_params["explaintext"] == "1"
      assert conn.query_params["exsentences"] == "3"
      assert Plug.Conn.get_req_header(conn, "user-agent") != []

      Req.Test.json(conn, %{
        "query" => %{"pages" => [%{"title" => "Лувр", "extract" => "Лувр — музей в Париже."}]}
      })
    end)

    details = Wikipedia.enrich(%PlaceDetails{wikipedia: "ru:Лувр"}, "ru")
    assert details.introduction == "Лувр — музей в Париже."
    assert URI.decode(details.wikipedia_url) == "https://ru.wikipedia.org/wiki/Лувр"
  end

  test "resolves a foreign article through language links" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case conn.host do
        "fr.wikipedia.org" ->
          assert conn.query_params["lllang"] == "en"

          Req.Test.json(conn, %{
            "query" => %{
              "pages" => [%{"langlinks" => [%{"lang" => "en", "title" => "Eiffel Tower"}]}]
            }
          })

        "en.wikipedia.org" ->
          assert conn.query_params["titles"] == "Eiffel Tower"

          Req.Test.json(conn, %{
            "query" => %{
              "pages" => [%{"title" => "Eiffel Tower", "extract" => "A tower in Paris."}]
            }
          })
      end
    end)

    assert %{introduction: "A tower in Paris."} =
             Wikipedia.enrich(%PlaceDetails{wikipedia: "fr:Tour Eiffel"}, "en")
  end

  test "uses a Wikidata sitelink when no Wikipedia reference is available" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      if conn.host == "www.wikidata.org" do
        assert conn.query_params["ids"] == "Q243"
        assert conn.query_params["sitefilter"] == "ruwiki"

        Req.Test.json(conn, %{
          "entities" => %{
            "Q243" => %{"sitelinks" => %{"ruwiki" => %{"title" => "Эйфелева башня"}}}
          }
        })
      else
        assert conn.host == "ru.wikipedia.org"

        Req.Test.json(conn, %{
          "query" => %{
            "pages" => [%{"title" => "Эйфелева башня", "extract" => "Башня в Париже."}]
          }
        })
      end
    end)

    assert %{introduction: "Башня в Париже."} =
             Wikipedia.enrich(%PlaceDetails{wikidata: "Q243"}, "ru")
  end

  test "missing articles, disambiguation, and failures leave details intact" do
    details = %PlaceDetails{wikipedia: "en:Louvre", opening_hours: "24/7"}

    for page <- [
          %{"missing" => true},
          %{
            "title" => "Louvre",
            "extract" => "Ambiguous",
            "pageprops" => %{"disambiguation" => ""}
          }
        ] do
      Req.Test.stub(__MODULE__, &Req.Test.json(&1, %{"query" => %{"pages" => [page]}}))
      assert Wikipedia.enrich(details, "en") == details
    end

    Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, 429, "Retry later"))
    assert Wikipedia.enrich(details, "en") == details

    assert Wikipedia.enrich(%PlaceDetails{wikipedia: "https://untrusted.example"}, "en").introduction ==
             nil
  end
end
