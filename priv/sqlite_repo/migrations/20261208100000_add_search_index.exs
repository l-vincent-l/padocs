defmodule Padocs.SqliteRepo.Migrations.AddSearchIndex do
  @moduledoc """
  The search index, in the database (see `Padocs.Document.Search`):

  - `search_documents`: one row per indexed document, with the text of its
    body, to cut the snippets from, and the `updated_at` of the document
    when it was indexed, to index again at start those changed since;
  - `search_index`: an FTS5 table of the stems of their titles and bodies,
    its `rowid` the `id` of their row in `search_documents`. Contentless: it
    keeps only the index, not the stems themselves.

  The rank weighs a word of the title as five of the body.
  """
  use Ecto.Migration

  def up do
    create table(:search_documents) do
      add :document_id, :binary_id, null: false
      add :text, :text, null: false
      add :indexed_at, :utc_datetime_usec, null: false
    end

    create unique_index(:search_documents, [:document_id])

    execute """
    CREATE VIRTUAL TABLE search_index USING fts5(
      title, body, content = '', contentless_delete = 1, tokenize = 'unicode61'
    )
    """

    execute "INSERT INTO search_index(search_index, rank) VALUES ('rank', 'bm25(5.0, 1.0)')"
  end

  def down do
    execute "DROP TABLE search_index"
    drop table(:search_documents)
  end
end
