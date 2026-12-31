defmodule HamsterTravel.Repo.Migrations.ImportSeychelles do
  use Ecto.Migration

  @disable_ddl_transaction true
  def up do
    HamsterTravel.Planning.JournalImport.import_edition("pochuvstvuy-sebya-bogatym-seyshely")
  end

  # Preserve journals and subsequent editorial changes across a release rollback.
  def down, do: :ok
end
