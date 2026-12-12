defmodule Padocs.SqliteRepo.Migrations.AddDeletingAtToFiles do
  @moduledoc """
  Adds `deleting_at` to `files` so pending files can be reserved atomically for
  deletion before removing their remote bytes, preventing races with
  `Padocs.Files.attach/3` while allowing failed deletions to be retried.
  """
  use Ecto.Migration

  def change do
    alter table(:files) do
      add :deleting_at, :utc_datetime_usec
    end
  end
end
