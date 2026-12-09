defmodule Padocs.Document.SearchDocument do
  @moduledoc """
  A document in the search index (see `Padocs.Document.Search`): the text of
  its body when it was indexed, to cut the snippets from, and its
  `updated_at` then. Its `id` is the `rowid` of the stems of its title and
  body in the FTS5 table `search_index`.
  """
  use Ecto.Schema

  schema "search_documents" do
    field :document_id, :binary_id
    field :text, :string
    field :indexed_at, :utc_datetime_usec
  end
end
