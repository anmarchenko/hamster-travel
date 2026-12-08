Code.require_file("../../credo/checks/data_ownership.ex", __DIR__)

defmodule HamsterTravelChecks.DataOwnershipTest do
  use ExUnit.Case, async: true

  alias Credo.SourceFile
  alias Credo.Test.CheckRunner
  alias HamsterTravelChecks.DataOwnership

  setup_all do
    {:ok, _} = Application.ensure_all_started(:credo)
    :ok
  end

  test "allows owned queries and writes, including pipelines" do
    assert issues("""
           alias HamsterTravel.Mcp.Receipt
           alias HamsterTravel.Repo
           import Ecto.Query
           def receipts(user), do: Receipt |> where([r], r.user_id == ^user.id) |> Repo.all()
           def save(attrs), do: Repo.insert(Receipt.changeset(%Receipt{}, attrs))
           """) == []
  end

  test "allows exported data and public context APIs" do
    assert issues("""
           alias HamsterTravel.Planning
           alias HamsterTravel.Planning.Trip
           def name(%Trip{} = trip), do: trip.name
           def trips(user), do: Planning.search_trips(user)
           """) == []
  end

  test "rejects foreign schemas in direct and piped repo operations" do
    for expression <- [
          "Repo.all(Trip)",
          "Trip |> Repo.all()",
          "Repo.insert(%Trip{})",
          "Repo.insert_all(Trip, [])",
          "Repo.delete_all(Trip)"
        ] do
      assert_foreign("""
      alias HamsterTravel.Planning.Trip
      alias HamsterTravel.Repo
      def run, do: #{expression}
      """)
    end
  end

  test "rejects foreign query sources, joins, and qualified Ecto macros" do
    for expression <- [
          "from(t in Trip)",
          "Ecto.Query.from(t in Trip)",
          "from(r in Receipt, join: t in Trip, on: t.id == r.id)"
        ] do
      assert_foreign("""
      import Ecto.Query
      alias HamsterTravel.Planning.Trip
      alias HamsterTravel.Mcp.Receipt
      def run, do: #{expression}
      """)
    end
  end

  test "resolves grouped aliases, renamed aliases, and local changeset bindings" do
    assert_foreign("""
    alias HamsterTravel.Planning.{Trip, Activity}
    alias HamsterTravel.Repo, as: DB
    def run do
      changeset = Trip.changeset(%Trip{}, %{})
      DB.update(changeset)
    end
    """)

    assert_foreign("""
    alias HamsterTravel.Planning.Trip, as: Journey
    def run, do: HamsterTravel.Repo.get(Journey, "id")
    """)
  end

  test "rejects a foreign record bound by a function parameter" do
    assert_foreign("""
    alias HamsterTravel.Planning.Trip
    alias HamsterTravel.Repo
    def run(%Trip{} = trip), do: Repo.delete(trip)
    """)
  end

  test "rejects foreign data passed to Ecto.Multi" do
    assert_foreign("""
    alias HamsterTravel.Planning.Trip
    alias Ecto.Multi
    def run, do: Multi.new() |> Multi.insert(:trip, %Trip{})
    """)
  end

  test "does not treat interpolated foreign records as query sources" do
    assert issues("""
           alias HamsterTravel.Accounts.User
           alias HamsterTravel.Mcp.Receipt
           import Ecto.Query
           def run(%User{} = user), do: from(r in Receipt, where: r.user_id == ^user.id)
           """) == []
  end

  test "does not leak function or module bindings into later scopes" do
    assert issues("""
           alias HamsterTravel.Planning.Trip
           alias HamsterTravel.Mcp.Receipt
           alias HamsterTravel.Repo
           def inspect_trip(%Trip{} = record), do: record.name
           def save(record), do: Repo.insert(record)
           """) == []
  end

  test "treats public context API results as opaque rather than carrying argument schemas into results" do
    assert issues("""
           alias HamsterTravel.Accounts.User
           alias HamsterTravel.Mcp.Receipt
           alias HamsterTravel.Social
           import Ecto.Query
           def run(%User{} = user) do
             ids = Social.extract_policy_user_ids(user)
             from(r in Receipt, where: r.user_id in ^ids)
           end
           """) == []
  end

  test "handles Erlang calls and non-schema struct parameters" do
    assert issues("""
           alias HamsterTravel.Repo
           def run(%Money{} = price) do
             token = :crypto.hash(:sha256, "value")
             Repo.transaction(fn -> {price, token} end)
           end
           """) == []
  end

  test "rejects raw SQL and string table queries" do
    for expression <- [
          ~s|Repo.query!("DELETE FROM trips")|,
          ~s|Ecto.Adapters.SQL.query!(Repo, "SELECT * FROM trips")|,
          ~s|Repo.all("trips")|,
          ~s|from(t in "trips")|
        ] do
      assert [_ | _] =
               issues("alias HamsterTravel.Repo\nimport Ecto.Query\ndef run, do: #{expression}")
    end
  end

  test "leaves test fixture setup outside the ownership rule" do
    assert issues(
             "def run, do: HamsterTravel.Repo.all(HamsterTravel.Planning.Trip)",
             "test/support/fixtures.ex"
           ) == []
  end

  defp assert_foreign(source) do
    assert Enum.any?(issues(source), &(&1.message =~ "Planning"))
  end

  defp issues(body, filename \\ "lib/hamster_travel/mcp/sample.ex") do
    "defmodule HamsterTravel.Mcp.Sample do\n#{body}\nend\n"
    |> SourceFile.parse(filename)
    |> CheckRunner.run_check(DataOwnership, [])
  end
end
