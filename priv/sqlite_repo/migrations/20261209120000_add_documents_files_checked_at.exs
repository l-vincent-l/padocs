defmodule Padocs.SqliteRepo.Migrations.AddDocumentsFilesCheckedAt do
  @moduledoc """
  When the files of a document were last checked for those no version of
  it uses any more (see `Padocs.Files.delete_unused/1`): checked again once
  the document has changed since, and been left a day.
  """
  use Ecto.Migration

  def change do
    alter table(:documents) do
      add :files_checked_at, :utc_datetime_usec
    end
  end
end
