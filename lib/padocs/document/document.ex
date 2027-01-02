defmodule Padocs.Document.Document do
  @moduledoc """
  A collaborative document.

  Its Yjs content is the log of its updates (see `Padocs.Document.Update`),
  appended about every second while it is being edited (see
  `Padocs.Document.YPersistence`). `snapshot` caches their merge up to
  `snapshot_update_id`, rewritten by the compaction (see
  `Padocs.Document.History`): the content is the snapshot plus the updates
  after it. `excerpt` holds the first lines of its body, saved with each
  update to preview the document without decoding it, and `updated_at` is
  the last one (renaming also changes it).

  A document can be the sub-document of another, its `parent`, from which it
  inherits the accesses (see `Padocs.Document`).

  The sub-documents of a document are in the order of their `position`, from
  0 (see `Padocs.Document.place_document/4`).

  A deleted document goes to the trash with its sub-documents: `deleted_at`
  is set on each, `deleted_by` is the user who deleted it. Nobody reads it
  there; its owner, maybe by inheritance, restores it, or deletes it for good
  (see `Padocs.Document.trash_document/2`).

  Its links, to read or to write, are its `share_links` (see
  `Padocs.Document.ShareLink`), never read along with the document: only
  those who may share it see them. The column `public_token`, where the link
  to read was kept before, is no longer read (see ADR 0014).

  `role` is the reader's right on it, read along with it (see
  `Padocs.Document.get_document/2`); `snippet`, the fragment of its body
  matching a search (see `Padocs.Document.Search`); `has_children`, whether
  it has sub-documents (see `Padocs.Document.list_children/2`). Among
  "Shared with me" (see `Padocs.Document.list_shared_documents/2`),
  `link_token` is the token of a link to read the user saved, which opens
  the document, and `via_link` whether the user reaches it through a link.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @max_title_length 500

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "documents" do
    field :title, :string
    field :snapshot, :binary
    field :snapshot_update_id, :integer, default: 0
    field :excerpt, :string
    field :role, Ecto.Enum, values: [:owner, :editor, :viewer], virtual: true
    field :snippet, :any, virtual: true
    field :has_children, :boolean, virtual: true
    field :link_token, :string, virtual: true
    field :via_link, :boolean, virtual: true
    field :deleted_at, :utc_datetime_usec
    field :position, :integer
    field :files_checked_at, :utc_datetime_usec
    belongs_to :owner, Padocs.Accounts.User
    belongs_to :deleted_by, Padocs.Accounts.User
    belongs_to :parent, __MODULE__
    has_many :children, __MODULE__, foreign_key: :parent_id
    has_many :memberships, Padocs.Document.Membership
    has_many :share_links, Padocs.Document.ShareLink
    many_to_many :tags, Padocs.Document.Tag, join_through: Padocs.Document.TagDocument
    timestamps(type: :utc_datetime_usec)
  end

  @doc "Maximum allowed length for a document title."
  def max_title_length, do: @max_title_length

  @doc "Validates a document's editable attributes (`:title`)."
  def changeset(document, attrs) do
    document
    |> cast(attrs, [:title])
    |> validate_length(:title, max: @max_title_length, count: :graphemes)
  end
end
