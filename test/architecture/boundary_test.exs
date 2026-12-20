defmodule HamsterTravel.Architecture.BoundaryTest do
  use ExUnit.Case, async: false

  setup_all do
    {:ok, _} = Boundary.Mix.CompilerState.start_link()
    Boundary.Mix.load_app()
    %{view: Boundary.Mix.View.build()}
  end

  test "contexts can call another context's public API", %{view: view} do
    assert allowed?(view, HamsterTravel.Mcp, HamsterTravel.Planning)
    assert allowed?(view, HamsterTravel.Planning.Trips, HamsterTravel.Accounts)
  end

  test "context implementations remain private", %{view: view} do
    for internal <- [
          HamsterTravel.Planning.Trips,
          HamsterTravel.Planning.Policy,
          HamsterTravel.Planning.PubSub,
          HamsterTravel.Places.ActivitySearch,
          HamsterTravel.Places.HotelSearch,
          HamsterTravel.Places.StationSearch,
          HamsterTravel.Places.SearchPipeline
        ] do
      refute allowed?(view, HamsterTravel.Mcp, internal)
      refute allowed?(view, HamsterTravelWeb.Planning.ShowTrip, internal)
      refute allowed?(view, HamsterTravel.Mcp, internal, :alias_reference)
    end
  end

  test "exported schemas are available to contexts and the web", %{view: view} do
    for caller <- [HamsterTravel.Mcp, HamsterTravelWeb.Planning.ShowTrip] do
      assert allowed?(view, caller, HamsterTravel.Planning.Trip, :struct_expansion)
      assert allowed?(view, caller, HamsterTravel.Planning.Trip, :alias_reference)
    end
  end

  test "request limiting utilities are reusable by provider integrations", %{view: view} do
    assert allowed?(
             view,
             HamsterTravel.Places.GeoapifyRequestLimiter,
             HamsterTravel.Utilities.RequestLimiter
           )

    assert allowed?(view, HamsterTravel.Geo, HamsterTravel.Utilities.RequestLimiter)
    refute allowed?(view, HamsterTravel.Utilities.RequestLimiter, HamsterTravel.Places)
  end

  test "only contexts and infrastructure can use Repo", %{view: view} do
    assert allowed?(view, HamsterTravel.Planning.Trips, HamsterTravel.Repo)
    assert allowed?(view, HamsterTravel.Mcp, HamsterTravel.Repo)
    refute allowed?(view, HamsterTravelWeb.Planning.ShowTrip, HamsterTravel.Repo)
  end

  test "release operations are available to tooling but not the web", %{view: view} do
    assert allowed?(view, HamsterTravel.MixTasks, HamsterTravel.Release)
    refute allowed?(view, HamsterTravelWeb.Planning.ShowTrip, HamsterTravel.Release)
  end

  test "domain links and OAuth audience use the configured public endpoint origin" do
    assert HamsterTravel.Utilities.public_url() == HamsterTravelWeb.Endpoint.url()
    assert HamsterTravel.Mcp.oauth_resource() == HamsterTravelWeb.Endpoint.url() <> "/mcp"
  end

  test "web modules cannot build queries or bypass Repo through SQL adapters", %{view: view} do
    caller = HamsterTravelWeb.Planning.ShowTrip
    assert allowed?(view, caller, Ecto.Changeset)
    assert allowed?(view, caller, Ecto.Type)
    refute allowed?(view, caller, Ecto.Query)
    refute allowed?(view, caller, Ecto.Adapters.SQL)
  end

  test "domain code cannot call the web layer, including exported web modules", %{view: view} do
    for caller <- [
          HamsterTravel.Mcp,
          HamsterTravel.Geo,
          HamsterTravel.Packing,
          HamsterTravel.Planning.Trips,
          HamsterTravel.Accounts.User
        ],
        web <- [HamsterTravelWeb.Endpoint, HamsterTravelWeb.CoreComponents] do
      refute allowed?(view, caller, web)
    end

    assert allowed?(view, HamsterTravel.Application, HamsterTravelWeb.Endpoint)
  end

  defp allowed?(view, from, to, type \\ :call) do
    reference = %{
      from: from,
      to: to,
      type: type,
      mode: :runtime,
      from_function: {:example, 0},
      file: "architecture_test.ex",
      line: 1
    }

    not Enum.any?(Boundary.errors(view, [reference]), &match?({:invalid_reference, _}, &1))
  end
end
