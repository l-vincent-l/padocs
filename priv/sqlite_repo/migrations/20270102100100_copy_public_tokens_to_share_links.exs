defmodule Padocs.SqliteRepo.Migrations.CopyPublicTokensToShareLinks do
  @moduledoc """
  The public links, kept until now in `documents.public_token`, become the
  links to read of `share_links` (role `viewer`), with the same token: the
  links already given keep working.

  `documents.public_token` stays in place for one release (no longer read nor
  written) so that rolling back the migration remains possible without an
  immediate `DROP COLUMN`; the next release drops it (see ADR 0014). Because
  there is no dual-writing, deploying this release requires a single-node
  restart rather than mixed old/new nodes. `down/0` copies the links to read
  back into it and removes only `:viewer` links.

  In Elixir rather than SQL, the same for SQLite and libSQL (ecto_hrana); in
  batches, each row keeping the values stored by the adapter (ids, dates).
  """
  use Ecto.Migration

  import Ecto.Query

  @batch 500

  def up, do: copy_up(repo())

  def down, do: copy_down(repo())

  @doc "Copies the public tokens of `repo`'s documents into `share_links`."
  def copy_up(repo) do
    from(d in "documents",
      where: not is_nil(d.public_token),
      select: {d.id, d.public_token, d.owner_id, d.updated_at}
    )
    |> repo.all()
    |> Enum.chunk_every(@batch)
    |> Enum.each(fn batch ->
      rows =
        for {id, token, owner_id, updated_at} <- batch do
          %{
            id: Ecto.UUID.generate(),
            document_id: id,
            role: "viewer",
            token: token,
            created_by_id: owner_id,
            inserted_at: updated_at,
            updated_at: updated_at
          }
        end

      repo.insert_all("share_links", rows, on_conflict: :nothing)
    end)

    :ok
  end

  @doc "Copies the links to read of `repo` back into `documents.public_token`."
  def copy_down(repo) do
    {:ok, :ok} =
      repo.transact(fn ->
        links =
          repo.all(
            from s in "share_links", where: s.role == "viewer", select: {s.document_id, s.token}
          )

        repo.update_all(
          from(d in "documents", where: not is_nil(d.public_token)),
          set: [public_token: nil]
        )

        for {document_id, token} <- links do
          repo.update_all(from(d in "documents", where: d.id == ^document_id),
            set: [public_token: token]
          )
        end

        repo.delete_all(from s in "share_links", where: s.role == "viewer")
        {:ok, :ok}
      end)

    :ok
  end
end
