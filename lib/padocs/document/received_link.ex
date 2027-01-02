defmodule Padocs.Document.ReceivedLink do
  @moduledoc """
  A link a user received (see `Padocs.Document.ShareLink`): for a link to
  write, the source of their `:editor` role on its document and its
  sub-documents; for a link to read, a bookmark among "Shared with me",
  giving no role. `opened_at` is when they last accepted or saved it.

  Kept apart from the members (`Padocs.Document.Membership`): renewing or
  removing the link takes them all away, and the owner does not see them as
  members. A link, or a user, deleted takes its receptions along
  (`ON DELETE CASCADE`).
  """
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "received_links" do
    field :opened_at, :utc_datetime_usec
    belongs_to :user, Padocs.Accounts.User
    belongs_to :link, Padocs.Document.ShareLink
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
