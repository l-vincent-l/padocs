defmodule Padocs.Files do
  @moduledoc """
  The files of the documents: images, uploaded from the editor (into a
  document) or from a Word file being imported (without document until the
  import creates it, see `attach/3`).

  Their bytes are kept by the configured `Padocs.Files.Storage`, under
  `key/1`; a row of `Padocs.Files.StoredFile` says whose they are. Only
  PNG, JPEG, GIF and WebP images are taken, recognized by their first bytes
  whatever the browser says (no SVG, which could hold scripts), up to
  `max_bytes/0`, and stored without their metadata (a photo's GPS position,
  see `Padocs.Files.Metadata`).

  A file is read by whoever can read its document, or by anyone while the
  document has a public link (its id is only found in the document); a file
  without document, by its owner only. It is deleted with its document, for
  good (see `Padocs.Document.delete_document/1`), or once no version of the
  document uses it any more and no other document mentions it
  (`delete_unused/1`), the document left a day.

  A file without document is of use during its import only: one left so (an
  import stopped in the browser, the tab closed) is deleted after an hour by
  `Padocs.Files.Sweeper`, and a user holds at most `max_pending_bytes/0` of
  them at a time.
  """
  import Ecto.Query

  require Logger

  alias Padocs.Document
  alias Padocs.Document.{History, Policy, Update}
  alias Padocs.Files.{Fetch, Metadata}
  alias Padocs.Files.StoredFile
  alias Padocs.SqliteRepo, as: Repo

  @max_bytes 10_000_000

  @max_pending_bytes 200_000_000

  @doc "The largest file taken, in bytes."
  def max_bytes, do: @max_bytes

  @doc "The most bytes of files without document a user holds at a time."
  def max_pending_bytes, do: @max_pending_bytes

  @doc "The key of the file of `id` in the storage."
  def key(id), do: "files/#{id}"

  @doc "The path the browser gets the file of `id` at."
  def url(id), do: "/files/#{id}"

  @doc """
  Stores `data`, an image uploaded by `user`, in the document of
  `document_id`, which they must be able to write, or without document (`nil`)
  for an import. `{:ok, file}`, or `{:error, reason}`: `:forbidden`,
  `:unsupported_type`, `:too_large`, `:too_many_pending` (past
  `max_pending_bytes/0` without document) or `:storage`.
  """
  def upload(user, document_id, data) when is_binary(data) do
    with :ok <- check_writable(user, document_id),
         :ok <- check_size(data),
         {:ok, content_type} <- image_type(data),
         {:ok, data} <- Metadata.strip(data, content_type),
         :ok <- check_pending(user, document_id, data) do
      store(user, document_id, data, content_type)
    end
  end

  defp check_size(data) when byte_size(data) > @max_bytes, do: {:error, :too_large}
  defp check_size(data) when byte_size(data) == 0, do: {:error, :unsupported_type}
  defp check_size(_data), do: :ok

  defp check_writable(_user, nil), do: :ok

  defp check_writable(user, document_id) do
    case Document.get_document(document_id, user) do
      {:ok, document} ->
        if Policy.can?(document.role, :write), do: :ok, else: {:error, :forbidden}

      {:error, _} ->
        {:error, :forbidden}
    end
  end

  defp check_pending(_user, document_id, _data) when document_id != nil, do: :ok

  defp check_pending(user, nil, data) do
    pending =
      Repo.one(
        from f in StoredFile,
          where: f.owner_id == ^user.id and is_nil(f.document_id) and is_nil(f.deleting_at),
          select: coalesce(sum(f.size), 0)
      )

    if pending + byte_size(data) > @max_pending_bytes,
      do: {:error, :too_many_pending},
      else: :ok
  end

  # The row first, then the bytes: a file listed is stored, or its row is
  # removed again.
  defp store(user, document_id, data, content_type) do
    file =
      Repo.insert!(%StoredFile{
        document_id: document_id,
        owner_id: user.id,
        content_type: content_type,
        size: byte_size(data)
      })

    {module, opts} = storage()

    case module.put(opts, key(file.id), data, content_type) do
      :ok ->
        {:ok, file}

      {:error, reason} ->
        Logger.error("File #{file.id} not stored: #{inspect(reason)}")
        Repo.delete!(file)
        {:error, :storage}
    end
  end

  @doc """
  Copies the image at `url`, an external link of a file `user` imports,
  without document until the import creates it (see `upload/3`), the
  download guarded by `Padocs.Files.Fetch`. `{:ok, file}`, or
  `{:error, reason}`: those of `upload/3` and of `Padocs.Files.Fetch.get/2`.
  """
  def copy(user, url, fetch_opts \\ []) do
    with :ok <- check_pending(user, nil, <<0>>),
         {:ok, data} <- Fetch.get(url, fetch_opts) do
      upload(user, nil, data)
    end
  end

  @doc """
  The type of an image by its first bytes: `{:ok, content_type}`, or
  `{:error, :unsupported_type}`.
  """
  def image_type(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _::binary>>), do: {:ok, "image/png"}
  def image_type(<<0xFF, 0xD8, 0xFF, _::binary>>), do: {:ok, "image/jpeg"}
  def image_type(<<"GIF8", v, "a", _::binary>>) when v in [?7, ?9], do: {:ok, "image/gif"}
  def image_type(<<"RIFF", _size::32, "WEBP", _::binary>>), do: {:ok, "image/webp"}
  def image_type(_data), do: {:error, :unsupported_type}

  @doc """
  The file of `id`, if `user` (`nil` when not signed in) can read it:
  `{:ok, file}` or `{:error, :not_found}`.
  """
  def get_readable(id, user) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %StoredFile{deleting_at: nil} = file <- Repo.get(StoredFile, id),
         true <- readable?(file, user) do
      {:ok, file}
    else
      _ -> {:error, :not_found}
    end
  end

  defp readable?(%StoredFile{document_id: nil, owner_id: owner_id}, user),
    do: user != nil and user.id == owner_id

  defp readable?(%StoredFile{document_id: document_id}, user) do
    (user != nil and match?({:ok, _}, Document.get_document(document_id, user))) or
      Document.public_token(document_id) != nil
  end

  @doc "How to send `file` to a browser (see `c:Padocs.Files.Storage.serve/2`)."
  def serve(%StoredFile{id: id}) do
    {module, opts} = storage()
    module.serve(opts, key(id))
  end

  @doc "The bytes of `file`: `{:ok, data}` or `{:error, reason}`."
  def read(%StoredFile{id: id}) do
    {module, opts} = storage()
    module.read(opts, key(id))
  end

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

  @doc """
  Deletes the files of `ids` that `user` uploaded for an import that failed,
  rows and bytes: those still without document; the others are left alone.
  """
  def discard(user, ids) when is_list(ids) do
    case for(id <- ids, {:ok, id} <- [Ecto.UUID.cast(id)], do: id) do
      [] ->
        :ok

      ids ->
        now = DateTime.utc_now()

        # Reserve atomically before touching storage so a concurrent `attach/3`
        # cannot attach a file whose bytes are being deleted; any failed blob
        # deletion keeps `deleting_at` set for `delete_pending/1` to retry.
        {_count, reserved} =
          Repo.update_all(
            from(f in StoredFile,
              where:
                f.id in ^ids and f.owner_id == ^user.id and is_nil(f.document_id) and
                  is_nil(f.deleting_at),
              select: f.id
            ),
            set: [deleting_at: now]
          )

        case delete_stored_ids(reserved) do
          [] ->
            :ok

          deleted ->
            Repo.delete_all(
              from(f in StoredFile,
                where: f.id in ^deleted and is_nil(f.document_id) and not is_nil(f.deleting_at)
              )
            )

            :ok
        end
    end
  end

  @doc """
  Deletes the files without document uploaded before `before`, a
  `DateTime`, rows and bytes: those of imports never done (and any previous
  deletions whose storage call failed). The number deleted.
  """
  def delete_pending(before) do
    now = DateTime.utc_now()

    {_count, reserved} =
      Repo.update_all(
        from(f in StoredFile,
          where:
            (is_nil(f.document_id) and is_nil(f.deleting_at) and f.inserted_at < ^before) or
              not is_nil(f.deleting_at),
          select: f.id
        ),
        set: [deleting_at: now]
      )

    reserved
    |> delete_stored_ids()
    |> delete_reserved_rows(nil)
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

  defp delete_stored_ids([]), do: []

  defp delete_stored_ids(ids) do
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

  ## Files no version uses

  @file_url ~r"/files/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})"

  @doc """
  The ids of the files `state`, a Yjs state, mentions: an image's URL, or a
  link to it.
  """
  def mentioned_ids(state) when is_binary(state) do
    @file_url
    |> Regex.scan(state, capture: :all_but_first)
    |> MapSet.new(fn [id] -> id end)
  end

  @doc """
  Deletes the files of the document of `id` that no point of its history
  shows, rows and bytes: an image removed, which no version restored would
  bring back. Kept, though, when another document mentions it, even only in
  its history (an image copied from one document to another, whose file
  stays the first's). The number deleted.

  The document is expected to be left alone: an image removed then put back
  (undone) while this runs could be deleted. `delete_unused_files/2` waits
  for a document to be left a day.
  """
  def delete_unused(id) do
    own =
      Repo.all(
        from f in StoredFile,
          where: f.document_id == ^id and is_nil(f.deleting_at),
          select: f.id
      )

    with [_ | _] <- own,
         used = History.reduce_states(id, MapSet.new(), &MapSet.union(mentioned_ids(&1), &2)),
         [_ | _] = unused <- Enum.reject(own, &MapSet.member?(used, &1)),
         [_ | _] = unused <- Enum.reject(unused, &mentioned_elsewhere?(&1, id)) do
      now = DateTime.utc_now()

      # Reserve files before touching remote storage so failed deletions keep
      # `deleting_at` set and are retried by `delete_pending/1` without
      # resetting `files_checked_at` (which would starve other documents).
      reserved =
        unused
        |> Enum.chunk_every(500)
        |> Enum.flat_map(fn chunk ->
          {_count, ids} =
            Repo.update_all(
              from(f in StoredFile,
                where: f.id in ^chunk and f.document_id == ^id and is_nil(f.deleting_at),
                select: f.id
              ),
              set: [deleting_at: now]
            )

          ids
        end)

      reserved
      |> delete_stored_ids()
      |> delete_reserved_rows(id)
    else
      _ -> 0
    end
  end

  defp delete_reserved_rows([], _document_id), do: 0

  defp delete_reserved_rows(ids, document_id) do
    ids
    |> Enum.chunk_every(500)
    |> Enum.reduce(0, fn chunk, total ->
      query =
        if document_id do
          from(f in StoredFile,
            where: f.id in ^chunk and f.document_id == ^document_id and not is_nil(f.deleting_at)
          )
        else
          from(f in StoredFile, where: f.id in ^chunk and not is_nil(f.deleting_at))
        end

      {count, _} = Repo.delete_all(query)
      total + count
    end)
  end

  # In the log of another document: the raw updates, which keep even what
  # was deleted since.
  defp mentioned_elsewhere?(file_id, document_id) do
    Repo.exists?(
      from u in Update,
        where:
          u.document_id != ^document_id and
            fragment("instr(?, cast(? AS BLOB)) > 0", u.data, ^url(file_id))
    )
  end

  @doc """
  Runs `delete_unused/1` on at most `limit` documents left since before
  `before`, a `DateTime`, and changed since their files were last checked.
  Each is claimed first (`files_checked_at`), so that two nodes do not
  check the same. The number of files deleted.
  """
  def delete_unused_files(before, limit \\ 20) do
    ids =
      Repo.all(
        from d in Document.Document,
          as: :document,
          where:
            d.updated_at < ^before and
              (is_nil(d.files_checked_at) or d.files_checked_at < d.updated_at) and
              exists(from f in StoredFile, where: f.document_id == parent_as(:document).id),
          order_by: d.updated_at,
          limit: ^limit,
          select: d.id
      )

    now = DateTime.utc_now()

    ids
    |> Enum.filter(fn id ->
      {claimed, _} =
        Repo.update_all(
          from(d in Document.Document,
            where:
              d.id == ^id and d.updated_at < ^before and
                (is_nil(d.files_checked_at) or d.files_checked_at < d.updated_at)
          ),
          set: [files_checked_at: now]
        )

      claimed == 1
    end)
    |> Enum.map(&delete_unused/1)
    |> Enum.sum()
  end

  defp storage, do: Application.fetch_env!(:padocs, __MODULE__) |> Keyword.fetch!(:storage)
end
