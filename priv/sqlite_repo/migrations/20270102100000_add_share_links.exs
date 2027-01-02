defmodule Padocs.SqliteRepo.Migrations.AddShareLinks do
  @moduledoc """
  The links sharing a document (see ADR 0014): `share_links`, at most one per
  document and role, `viewer` (read, without an account: the public link) or
  `editor` (write, with an account, the document and its sub-documents);
  `received_links`, the users who accepted a link to write, or saved a link
  to read among "Shared with me". Removing a link, a document or a user takes
  its rows along (`ON DELETE CASCADE`).
  """
  use Ecto.Migration

  def change do
    create table(:share_links, primary_key: false) do
      add :id, :uuid, primary_key: true

      add :document_id, references(:documents, type: :uuid, on_delete: :delete_all),
        null: false

      add :role, :string, null: false
      add :token, :string, null: false
      add :created_by_id, references(:users, type: :uuid, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:share_links, [:document_id, :role])
    create unique_index(:share_links, [:token])

    create table(:received_links, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), null: false
      add :link_id, references(:share_links, type: :uuid, on_delete: :delete_all), null: false
      add :opened_at, :utc_datetime_usec, null: false
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create unique_index(:received_links, [:link_id, :user_id])
    create index(:received_links, [:user_id])
  end
end
