defmodule Padocs.SqliteRepo.Migrations.AddQueryIndexes do
  @moduledoc """
  Adds missing indexes used by access checks (`memberships.user_id`),
  owner document listings (`documents.owner_id, updated_at`) and sibling
  ordering (`documents.parent_id, position`).
  """
  use Ecto.Migration

  def change do
    create index(:memberships, [:user_id])
    create index(:documents, [:owner_id, :updated_at])
    create index(:documents, [:parent_id, :position])
  end
end
