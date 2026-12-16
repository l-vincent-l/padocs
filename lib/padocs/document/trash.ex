defmodule Padocs.Document.Trash do
  @moduledoc """
  Soft-deleting (trash), restoring, and permanently deleting documents along
  with their sub-documents, stored files, unused tags, and search entries.
  """
  import Ecto.Query

  alias Padocs.Document.{Document, Queries, SearchIndex, Tags}
  alias Padocs.Files.Store, as: FileStore
  alias Padocs.SqliteRepo, as: Repo

  @doc """
  Deletes the document of `id` for good, with its sub-documents and their
  files (`ON DELETE CASCADE`), then the bytes of those files.
  """
  def delete_document(id) do
    {:ok, deleted} = Repo.transact(fn -> delete_document_in_tx(id) end)
    finalize_delete(deleted)
  end

  @doc """
  Deletes the document of `id` for good only if it is still active (not in the
  trash), has a blank title, and has no sub-documents, re-checked atomically
  under the write lock (for `Padocs.Document.YPersistence.unbind/3`). Returns
  `:deleted` or `:skipped`.
  """
  def delete_empty_document(id) do
    result =
      Repo.transact(fn ->
        row =
          Repo.one(
            from d in Document,
              as: :document,
              where:
                d.id == ^id and
                  is_nil(d.deleted_at) and
                  not exists(from c in Document, where: c.parent_id == parent_as(:document).id),
              select: {:found, d.title}
          )

        case row do
          {:found, title} when is_nil(title) ->
            user_ids = Queries.access_user_ids(id)
            {:ok, deleted} = delete_document_in_tx(id)
            {:ok, {:deleted, deleted, user_ids}}

          {:found, title} when is_binary(title) ->
            if String.trim(title) == "" do
              user_ids = Queries.access_user_ids(id)
              {:ok, deleted} = delete_document_in_tx(id)
              {:ok, {:deleted, deleted, user_ids}}
            else
              {:ok, :skipped}
            end

          nil ->
            {:ok, :skipped}
        end
      end)

    case result do
      {:ok, {:deleted, deleted, user_ids}} ->
        finalize_delete(deleted)
        Queries.broadcast_access_reloaded(id)
        Queries.broadcast_public_deleted(id)
        Queries.broadcast_to_users(user_ids, {:document_deleted, id})
        :deleted

      {:ok, :skipped} ->
        :skipped
    end
  end

  @doc """
  Puts the document of `id` in the trash, with those of its sub-documents not
  there yet, if `user` can share it (its owner, maybe by inheritance). Nobody
  reads them then. `{:document_deleted, id}` is broadcast on
  `Queries.user_topic/1` for the affected users, for the pages showing them.
  """
  def trash_document(user, id) do
    now = DateTime.utc_now()

    result =
      Queries.authorized(user, id, :share, fn document ->
        ids = Queries.subtree_ids(document.id)
        user_ids = Queries.subtree_access_user_ids(document.id, ids)

        {_, trashed} =
          Repo.update_all(
            from(d in Document,
              where: d.id in ^ids and is_nil(d.deleted_at),
              select: d.id
            ),
            set: [deleted_at: now, deleted_by_id: user.id]
          )

        {:ok, {trashed, user_ids}}
      end)

    with {:ok, {trashed, user_ids}} <- result do
      for id <- trashed do
        # Their DocServers, if running, drop all the roles: the clients leave
        Queries.broadcast_access_reloaded(id)
        Queries.broadcast_public_deleted(id)
        Queries.broadcast_to_users(user_ids, {:document_deleted, id})
      end

      :ok
    end
  end

  @doc """
  The documents in `user`'s trash, the last deleted first: those they own now,
  maybe by inheritance.
  """
  def list_trash(user) do
    fields = Queries.listed_fields()

    trash(user)
    |> order_by([document: d], desc: d.deleted_at)
    |> select([document: d], struct(d, ^fields))
    |> Repo.all()
  end

  @doc """
  Takes the document of `id` out of `user`'s trash, with the sub-documents
  deleted along with it. `{:ok, document}`, or `{:error, :not_found}` for a
  document not in their trash.
  """
  def restore_document(user, id) do
    result =
      Repo.transact(fn ->
        with {:ok, document} <- in_trash(user, id) do
          ids = Queries.subtree_ids(document.id)

          {_, restored} =
            Repo.update_all(
              from(d in Document,
                where: d.id in ^ids and d.deleted_at == ^document.deleted_at,
                select: d.id
              ),
              set: [deleted_at: nil, deleted_by_id: nil]
            )

          {:ok, {%{document | deleted_at: nil}, restored}}
        end
      end)

    with {:ok, {document, restored}} <- result do
      for id <- restored, do: Queries.broadcast_access_reloaded(id)
      {:ok, document}
    end
  end

  @doc """
  Deletes for good the document of `id`, in `user`'s trash, with its
  sub-documents. `:ok`, or `{:error, :not_found}`.
  """
  def purge_document(user, id) do
    result =
      Repo.transact(fn ->
        with {:ok, document} <- in_trash(user, id) do
          delete_document_in_tx(document.id)
        end
      end)

    with {:ok, deleted} <- result do
      finalize_delete(deleted)
    end
  end

  @doc "Deletes for good the documents of `user`'s trash."
  def empty_trash(user) do
    for document <- list_trash(user), do: purge_document(user, document.id)
    :ok
  end

  defp delete_document_in_tx(id) do
    ids = Queries.subtree_ids(id)
    file_ids = FileStore.list_ids(ids)
    Repo.delete_all(from d in Document, where: d.id == ^id)
    Tags.delete_unused_tags()
    {:ok, {ids, file_ids}}
  end

  defp finalize_delete({ids, file_ids}) do
    FileStore.delete_stored(file_ids)
    Enum.each(ids, &SearchIndex.changed/1)
    :ok
  end

  # The documents in the trash `user` can restore or delete for good: those
  # they are the owner of now, maybe by inheritance (ranks/1 ignores the
  # trash), as was needed to put them there. Not by having deleted them: they
  # may since have lost that right, e.g. the document moved away. Only those
  # deleted with none of their parents, the others going with them.
  defp trash(user) do
    owner_rank = Queries.rank(:owner)

    from d in Document,
      as: :document,
      join: a in subquery(Queries.ranks(user)),
      on: a.id == d.id and a.rank == ^owner_rank,
      left_join: p in Document,
      on: p.id == d.parent_id,
      where: not is_nil(d.deleted_at) and is_nil(p.deleted_at)
  end

  # Checks ownership by walking up only `id`'s ancestors (`O(depth)`) rather
  # than recomputing `ranks/1` across the entire tree under the write lock.
  defp in_trash(user, id) do
    fields = Queries.listed_fields()

    with {:ok, id} <- Ecto.UUID.cast(id),
         %Document{} = document <-
           from(d in Document,
             as: :document,
             left_join: p in Document,
             on: p.id == d.parent_id,
             where:
               d.id == ^id and
                 not is_nil(d.deleted_at) and
                 is_nil(p.deleted_at) and
                 fragment(
                   """
                   EXISTS (
                     WITH RECURSIVE up(id, parent_id, owner_id) AS (
                       SELECT ?, ?, ?
                       UNION ALL
                       SELECT a.id, a.parent_id, a.owner_id
                       FROM documents AS a JOIN up ON a.id = up.parent_id
                     )
                     SELECT 1 FROM up WHERE up.owner_id = ?
                   )
                   """,
                   d.id,
                   d.parent_id,
                   d.owner_id,
                   ^user.id
                 ),
             select: struct(d, ^fields)
           )
           |> Repo.one() do
      {:ok, document}
    else
      _ -> {:error, :not_found}
    end
  end
end
