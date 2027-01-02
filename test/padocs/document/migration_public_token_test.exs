defmodule Padocs.Document.MigrationPublicTokenTest do
  @moduledoc """
  The public links kept in `documents.public_token` become links to read
  (priv/sqlite_repo/migrations/20270102100100_copy_public_tokens_to_share_links.exs).
  """
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.ShareLink
  alias Padocs.Fixtures
  alias Padocs.SqliteRepo, as: Repo

  # The migration is compiled when the test runs, not with the project: it is
  # reached through the context, so that the compiler does not look for it.
  setup_all do
    migration = Padocs.SqliteRepo.Migrations.CopyPublicTokensToShareLinks

    unless Code.ensure_loaded?(migration) do
      Code.require_file(
        "priv/sqlite_repo/migrations/20270102100100_copy_public_tokens_to_share_links.exs",
        File.cwd!()
      )
    end

    %{migration: migration}
  end

  defp put_public_token(document, token) do
    Repo.update_all(from(d in "documents", where: d.id == ^document.id),
      set: [public_token: token]
    )
  end

  defp public_token(document),
    do: Repo.one(from d in "documents", where: d.id == ^document.id, select: d.public_token)

  setup do
    owner = Fixtures.confirmed_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Ancien lien"})}
  end

  test "a public token becomes a link to read, with the same token", %{
    migration: migration,
    owner: owner,
    document: document
  } do
    put_public_token(document, "legacy-token")
    other = Fixtures.create_document!(owner, %{title: "Sans lien"})

    assert :ok = migration.copy_up(Repo)

    assert {:ok, %{id: id}} = Document.get_public_document("legacy-token")
    assert id == document.id
    assert Document.read_link_token(document.id) == "legacy-token"
    assert Document.read_link_token(other.id) == nil

    assert [%{role: :viewer, created_by_id: created_by_id}] = Repo.all(ShareLink)
    assert created_by_id == owner.id

    # the column stays, for the nodes of the previous release
    assert public_token(document) == "legacy-token"

    # run again, nothing more
    assert :ok = migration.copy_up(Repo)
    assert Repo.aggregate(ShareLink, :count) == 1
  end

  test "down copies the links to read back and leaves write links alone", %{
    migration: migration,
    owner: owner,
    document: document
  } do
    token = Fixtures.read_link!(owner, document)
    write = Fixtures.write_link!(owner, document)

    assert :ok = migration.copy_down(Repo)

    assert public_token(document) == token
    assert Repo.aggregate(from(s in ShareLink, where: s.role == :viewer), :count) == 0
    assert {:ok, _, _} = Padocs.Document.get_link(write, :editor)
  end

  test "down clears stale public_token for migrated links that were later disabled", %{
    migration: migration,
    owner: owner,
    document: document
  } do
    put_public_token(document, "revoked-legacy-token")
    assert :ok = migration.copy_up(Repo)
    assert :ok = Document.disable_link(owner, document.id, :viewer)

    assert :ok = migration.copy_down(Repo)

    assert public_token(document) == nil
  end
end
