Code.require_file("../../credo/checks/module_placement.ex", __DIR__)

defmodule HamsterTravelChecks.ModulePlacementTest do
  use ExUnit.Case, async: true

  alias Credo.SourceFile
  alias Credo.Test.CheckRunner
  alias HamsterTravelChecks.ModulePlacement

  setup_all do
    {:ok, _} = Application.ensure_all_started(:credo)
    {config, _} = Code.eval_file(".credo.exs")
    params = Keyword.fetch!(hd(config.configs).checks.enabled, ModulePlacement)
    %{params: params}
  end

  test "allows registered context entry points and infrastructure", %{params: params} do
    for name <- params[:contexts] ++ params[:infrastructure] do
      filename = "lib/hamster_travel/#{Macro.underscore(name)}.ex"
      assert issues("HamsterTravel.#{name}", filename, params) == []
    end
  end

  test "allows context internals and shared utilities", %{params: params} do
    for name <- params[:contexts] ++ ["Utilities"] do
      filename = "lib/hamster_travel/#{Macro.underscore(name)}/nested/helper.ex"
      assert issues("HamsterTravel.#{name}.Nested.Helper", filename, params) == []
    end
  end

  test "rejects a helper at the application root with an actionable location", %{params: params} do
    assert [issue] =
             issues("HamsterTravel.PhotoUpload", "lib/hamster_travel/photo_upload.ex", params)

    assert issue.line_no == 1
    assert issue.trigger == "HamsterTravel.PhotoUpload"
    assert issue.message =~ "HamsterTravel.Utilities"
  end

  test "rejects namespaces and directories that disagree", %{params: params} do
    examples = [
      {"HamsterTravel.PhotoUpload", "lib/hamster_travel/utilities/photo_upload.ex"},
      {"HamsterTravel.Utilities.PhotoUpload", "lib/hamster_travel/photo_upload.ex"},
      {"HamsterTravel.Accounts.User", "lib/hamster_travel/user.ex"},
      {"HamsterTravel.Accounts.User", "lib/hamster_travel/planning/user.ex"},
      {"HamsterTravel.Accounts", "lib/hamster_travel/accounts/internal.ex"},
      {"HamsterTravel.Accounts", "lib/hamster_travel/account_helpers.ex"},
      {"HamsterTravel.Utilities", "lib/hamster_travel/utilities.ex"},
      {"HamsterTravel.Repo.Helper", "lib/hamster_travel/repo/helper.ex"}
    ]

    for {name, filename} <- examples do
      assert [_] = issues(name, filename, params)
    end
  end

  test "requires explicit registration of new contexts", %{params: params} do
    assert [_] = issues("HamsterTravel.Media", "lib/hamster_travel/media.ex", params)
    assert [_] = issues("HamsterTravel.Media.Photo", "lib/hamster_travel/media/photo.ex", params)

    params = Keyword.update!(params, :contexts, &["Media" | &1])
    assert issues("HamsterTravel.Media", "lib/hamster_travel/media.ex", params) == []
    assert issues("HamsterTravel.Media.Photo", "lib/hamster_travel/media/photo.ex", params) == []
  end

  test "checks each fully qualified module and permits relative nested modules", %{params: params} do
    source = """
    defmodule HamsterTravel.Accounts.User do
      defmodule Options do
      end
    end

    defmodule HamsterTravel.PhotoUpload do
    end
    """

    assert [issue] =
             source
             |> SourceFile.parse("lib/hamster_travel/accounts/user.ex")
             |> CheckRunner.run_check(ModulePlacement, params)

    assert issue.line_no == 6
  end

  test "leaves web modules, test helpers and Mix tooling outside this rule", %{params: params} do
    examples = [
      {"HamsterTravel", "lib/hamster_travel.ex"},
      {"HamsterTravelWeb.CoreComponents", "lib/hamster_travel_web/components/core_components.ex"},
      {"HamsterTravel.AccountsFixtures", "test/support/fixtures/accounts_fixtures.ex"},
      {"HamsterTravel.MixProject", "mix.exs"}
    ]

    for {name, filename} <- examples do
      assert issues(name, filename, params) == []
    end
  end

  defp issues(name, filename, params) do
    "defmodule #{name} do\nend\n"
    |> SourceFile.parse(filename)
    |> CheckRunner.run_check(ModulePlacement, params)
  end
end
