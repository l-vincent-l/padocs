defmodule Padocs.Files.Store do
  @moduledoc """
  Low-level file row attachment and storage deletion helpers shared between
  `Padocs.Files` and `Padocs.Document` without creating a circular dependency.
  """
  import Ecto.Query

  require Logger

  alias Padocs.Files.StoredFile
  alias Padocs.SqliteRepo, as: Repo

  @doc "The key of the file of `id` in the storage."
  def key(id), do: "files/#{id}"

  @doc "Returns the configured `{storage_module, opts}` tuple."
  def storage, do: Application.fetch_env!(:padocs, __MODULE__) |> Keyword.fetch!(:storage)

  @doc """
  Puts the files of `ids` that `user` uploaded without document, for an
  import, into the document of `document_id`; the others are left alone.
  """
  def attach(user, ids, document_id) when is_list(ids) do
    case for(id <- ids, {:ok, id} <- [Ecto.UUID.cast(id)], do: id) do
      [] ->
        :ok

      ids ->
        deleting? =
          Repo.exists?(
            from f in StoredFile,
              where:
                f.id in ^ids and f.owner_id == ^user.id and is_nil(f.document_id) and
                  not is_nil(f.deleting_at)
          )

        if deleting? do
          {:error, :file_deleted}
        else
          Repo.update_all(
            from(f in StoredFile,
              where:
                f.id in ^ids and f.owner_id == ^user.id and is_nil(f.document_id) and
                  is_nil(f.deleting_at)
            ),
            set: [document_id: document_id]
          )

          :ok
        end
    end
  end

  @doc "The ids of the files of the documents of `document_ids`."
  def list_ids([]), do: []

  def list_ids(document_ids) do
    Repo.all(from f in StoredFile, where: f.document_id in ^document_ids, select: f.id)
  end

  @doc """
  Deletes the bytes of the files of `ids`, whose rows are gone with their
  documents. A failure is logged: the bytes stay, unreachable.
  """
  def delete_stored(ids) do
    _ = delete_stored_ids(ids)
    :ok
  end

  @doc """
  Deletes the bytes of the files of `ids` in parallel, returning the ids whose
  storage deletion succeeded.
  """
  def delete_stored_ids([]), do: []

  def delete_stored_ids(ids) do
    {module, opts} = storage()

    ids
    |> Task.async_stream(
      fn id -> {id, module.delete(opts, key(id))} end,
      max_concurrency: 8,
      ordered: false,
      timeout: :infinity
    )
    |> Enum.reduce([], fn
      {:ok, {id, :ok}}, acc ->
        [id | acc]

      {:ok, {id, {:error, reason}}}, acc ->
        Logger.warning("File #{id} not deleted: #{inspect(reason)}")
        acc

      {:exit, reason}, acc ->
        Logger.warning("File deletion task exited: #{inspect(reason)}")
        acc
    end)
  end
end
