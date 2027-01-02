defmodule Padocs.Document.ShareLink do
  @moduledoc """
  A link sharing a document (see ADR 0014), at most one per document and
  role, whose `token` is the secret of its URL:

    * `:viewer`, the link to read (`/p/<token>`): anyone with it reads the
      document live, without an account, but not its sub-documents. It gives
      no role; a signed-in user may save it among "Shared with me" (a
      `Padocs.Document.ReceivedLink`).
    * `:editor`, the link to write (`/w/<token>`): a signed-in user who
      accepts it becomes an editor of the document and of its sub-documents,
      as a member would (ADR 0006), through their `ReceivedLink`.

  Renewing a link replaces it by another, with a new token; removing or
  renewing it removes its receptions along (see
  `Padocs.Document.Sharing.enable_link/3`).
  """
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "share_links" do
    field :role, Ecto.Enum, values: [:viewer, :editor]
    field :token, :string
    belongs_to :document, Padocs.Document.Document
    belongs_to :created_by, Padocs.Accounts.User
    has_many :received_links, Padocs.Document.ReceivedLink, foreign_key: :link_id
    timestamps(type: :utc_datetime_usec)
  end

  @doc "The roles a link gives: to read, or to write."
  def roles, do: [:viewer, :editor]
end
