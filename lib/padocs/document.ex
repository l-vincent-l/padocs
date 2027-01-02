defmodule Padocs.Document do
  @moduledoc """
  The documents and who may access them: their owner can do anything, editors
  (see `Padocs.Document.Membership`) read and write, viewers only read (see
  `Padocs.Document.Policy`).

  A document can have sub-documents, which inherit its accesses: a user's
  role on a document is the best they have on it or any of its ancestors.

  Functions taking a `user` only see and change what that user may: listings
  are filtered in their query, an action reads the user's role, then checks it
  with `Policy`. The others, without user, are for the server itself: e.g.
  YPersistence saves the documents being edited, whose DocServer checks the
  rights of the clients (see `Padocs.Document.Access`).

  The owner can also give a document two links (see `enable_link/3` and ADR
  0014): with the link to read, anyone reads the document, without an
  account, but not its sub-documents; a signed-in user who accepts the link
  to write becomes an editor of the document and of its sub-documents, a
  source of role besides the owner and the members.

  A change of a member's role or of the links is broadcast on
  `members_topic/1`, a rename or a change of tags on
  `Padocs.Document.YPersistence.topic/1`, and document lifecycle events
  (moves, reorders, deletions) on `user_topic/1` for the affected users.

  Focused responsibilities live in sub-modules behind this facade:
  `Padocs.Document.Queries`, `Padocs.Document.Tree`, `Padocs.Document.Trash`,
  `Padocs.Document.Sharing`, `Padocs.Document.Tags`, and
  `Padocs.Document.Export`.
  """
  import Ecto.Query
  # The messages of the changesets, translated where shown (see
  # PadocsWeb.CoreComponents.translate_error/1)
  use Gettext, backend: Padocs.Gettext

  alias Ecto.Changeset
  alias Padocs.Accounts.User
  alias Padocs.Files.Store, as: FileStore

  alias Padocs.Document.{
    Body,
    Document,
    Export,
    History,
    Queries,
    SearchIndex,
    Sharing,
    Tags,
    Trash,
    Tree,
    Update,
    Visit,
    YPersistence
  }

  alias Padocs.SqliteRepo, as: Repo

  # Largest Yjs state an import accepts.
  @max_import_bytes 5_000_000

  ## Delegated domain modules

  # Queries & access
  defdelegate listed_fields(), to: Queries
  defdelegate readable(query, user), to: Queries
  defdelegate get_document(user, id), to: Queries
  defdelegate has_children?(id), to: Queries
  defdelegate ancestor_ids(id), to: Queries
  defdelegate access_rights(id), to: Queries
  defdelegate members_topic(document_id), to: Queries
  defdelegate public_topic(document_id), to: Queries
  defdelegate user_topic(user_id), to: Queries

  # Export
  defdelegate markdown(document), to: Export
  defdelegate typst(document, lang \\ "fr"), to: Export
  defdelegate export_filename(document), to: Export
  defdelegate pdf(document, lang \\ "fr"), to: Export

  # Hierarchy & ordering
  defdelegate list_children(user, parents), to: Tree
  defdelegate list_ancestors(user, document), to: Tree
  defdelegate in_subtree(query, root_id), to: Tree
  defdelegate list_subtree_documents(user, root_id), to: Tree
  defdelegate create_sub_document(user, parent_id), to: Tree
  defdelegate place_document(user, id, sibling_id, place), to: Tree
  defdelegate move_document(user, id, parent_id, position \\ nil), to: Tree

  # Trash & permanent deletion
  defdelegate delete_document(id), to: Trash
  defdelegate delete_empty_document(id), to: Trash
  defdelegate trash_document(user, id), to: Trash
  defdelegate list_trash(user), to: Trash
  defdelegate restore_document(user, id), to: Trash
  defdelegate purge_document(user, id), to: Trash
  defdelegate empty_trash(user), to: Trash

  # Members & public links
  defdelegate change_share(attrs \\ %{}), to: Sharing
  defdelegate share_document(owner, document_id, attrs), to: Sharing
  defdelegate list_members(owner, document_id), to: Sharing
  defdelegate list_inherited_accesses(user, document_id), to: Sharing
  defdelegate change_member_role(owner, membership_id, role), to: Sharing
  defdelegate remove_member(owner, membership_id), to: Sharing
  defdelegate share_links(user, document_id), to: Sharing
  defdelegate inherited_write_link(user, document_id), to: Sharing
  defdelegate enable_link(user, document_id, role), to: Sharing
  defdelegate disable_link(user, document_id, role), to: Sharing
  defdelegate list_link_editors(user, document_id, limit \\ 10), to: Sharing
  defdelegate get_link(token, role), to: Sharing
  defdelegate get_public_document(token), to: Sharing
  defdelegate read_link_token(document_id), to: Sharing
  defdelegate write_link_status(user, token), to: Sharing
  defdelegate receive_write_link(user, token), to: Sharing
  defdelegate save_read_link(user, token), to: Sharing
  defdelegate unsave_read_link(user, token), to: Sharing
  defdelegate saved_read_link?(user, token), to: Sharing
  defdelegate link_access_source(user, document_id), to: Sharing
  defdelegate leave_link_access(user, document_id), to: Sharing
  defdelegate leave_write_link(user, document_id), to: Sharing
  defdelegate direct_link_document_ids(user, ids), to: Sharing

  # Tags
  defdelegate list_tags(document_id), to: Tags
  defdelegate with_tags(documents), to: Tags
  defdelegate visible_tags(user), to: Tags
  defdelegate search_tags(user, query), to: Tags
  defdelegate top_tags(user, limit), to: Tags
  defdelegate record_tag_search(user, tag_id), to: Tags
  defdelegate list_documents_tagged(user, tag_id), to: Tags
  defdelegate add_tag(user, document_id, label), to: Tags
  defdelegate remove_tag(user, document_id, tag_id), to: Tags

  ## Reading

  @doc "The documents `user` can read, last updated first, with their `role` on each."
  def list_documents(user) do
    Queries.readable_by(user)
    |> order_by(desc: :updated_at)
    |> Queries.with_roles()
  end

  @doc """
  The documents `user` opened last that they can still read, the last opened
  first, at most `limit` (see `opened/2`).
  """
  def list_recent_documents(user, limit \\ 30) do
    from(v in Visit,
      where: v.user_id == ^user.id,
      join: d in Document,
      as: :document,
      on: d.id == v.document_id,
      order_by: [desc: v.opened_at],
      limit: ^limit
    )
    |> Queries.readable(user)
    |> Queries.role_up(user)
    |> Repo.all()
    |> Enum.map(fn {document, rank} -> %{document | role: Queries.role(rank)} end)
  end

  @doc """
  The documents `user` owns, last updated first, at most `limit` (`nil`: all).
  Without the accesses' query: they read all those they own.
  """
  def list_own_documents(user, limit \\ nil) do
    fields = Queries.listed_fields()

    from(d in Document,
      where: d.owner_id == ^user.id and is_nil(d.deleted_at),
      order_by: [desc: d.updated_at],
      select: struct(d, ^fields)
    )
    |> limited(limit)
    |> Repo.all()
    |> Enum.map(&%{&1 | role: :owner})
  end

  @doc """
  The documents of others shared with `user`, last updated first, at most
  `limit` (`nil`: all): those they can read through a role, as a member or
  by a link to write they accepted, on them or one of their parents
  (`via_link` true for those reached through a link); and those whose link
  to read they saved (see `save_read_link/2`) without a role, with its
  `link_token` (see `Padocs.Document.Sharing.list_saved_read_links/2`).
  """
  def list_shared_documents(user, limit \\ nil) do
    shared =
      Queries.readable_by(user)
      |> where([document: d], d.owner_id != ^user.id)
      |> order_by(desc: :updated_at)
      |> limited(limit)
      |> Queries.with_roles()

    linked = Sharing.linked_document_ids(user, Enum.map(shared, & &1.id))
    shared = Enum.map(shared, &%{&1 | via_link: MapSet.member?(linked, &1.id)})

    (shared ++ Sharing.list_saved_read_links(user, limit))
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(& &1.updated_at, {:desc, DateTime})
    |> then(&if(limit, do: Enum.take(&1, limit), else: &1))
  end

  defp limited(query, nil), do: query
  defp limited(query, limit), do: limit(query, ^limit)

  @doc "The ids of all the documents, those in the trash included, for the search index."
  def list_document_ids, do: Repo.all(from d in Document, select: d.id)

  @doc """
  Among `ids`, the documents, those in the trash included, with the text of
  their body: `{document, text}`. For the search index (see
  `Padocs.Document.Search`).
  """
  def list_documents_with_text([]), do: []

  def list_documents_with_text(ids) do
    fields = [:snapshot, :snapshot_update_id | Queries.listed_fields()]

    documents =
      from(d in Document,
        where: d.id in ^ids,
        select: struct(d, ^fields)
      )
      |> Repo.all()

    contents = History.contents(documents)

    for document <- documents,
        do: {%{document | snapshot: nil}, Export.body(contents[document.id], :text)}
  end

  @doc """
  The document `user` opened last (see `opened/2`) if they can still read it,
  else the one last updated, else `nil`.
  """
  def last_opened(user) do
    last_id = Repo.one(from u in User, where: u.id == ^user.id, select: u.last_document_id)

    case last_id && Queries.get_document(user, last_id) do
      {:ok, document} ->
        %{document | role: nil}

      _ ->
        fields = Queries.listed_fields()

        Queries.readable_by(user)
        |> order_by([document: d], desc: d.updated_at)
        |> limit(1)
        |> select([document: d], struct(d, ^fields))
        |> Repo.one()
    end
  end

  @doc """
  Remembers that `user` opened `document`, for `last_opened/1` and
  `list_recent_documents/2`.
  """
  def opened(user, %Document{id: id}) do
    Repo.update_all(from(u in User, where: u.id == ^user.id), set: [last_document_id: id])

    Repo.insert!(
      %Visit{user_id: user.id, document_id: id, opened_at: DateTime.utc_now()},
      on_conflict: {:replace, [:opened_at]},
      conflict_target: [:user_id, :document_id]
    )

    :ok
  end

  @doc """
  The document of `id`, with in `snapshot` the full state of its content (see
  `History.content/1`).
  """
  def get_document!(id), do: Repo.get!(Document, id) |> with_content()

  @doc """
  The document of `id` that `user` can read, with its full reconstructed
  `snapshot` content (see `History.content/1`). Reads the role, snapshot, and
  uncompacted updates in one deferred read transaction, then merges outside it.
  """
  def get_document_with_content(user, id) do
    result =
      Repo.transact(
        fn ->
          with {:ok, document} <- Queries.get_document(user, id),
               {snapshot, snapshot_update_id} <-
                 Repo.one(
                   from d in Document,
                     where: d.id == ^document.id,
                     select: {d.snapshot, d.snapshot_update_id}
                 ) do
            document = %{document | snapshot: snapshot, snapshot_update_id: snapshot_update_id}
            {:ok, {document, History.tail_updates(document)}}
          else
            nil -> {:error, :not_found}
            error -> error
          end
        end,
        mode: :deferred
      )

    with {:ok, {document, updates}} <- result do
      {:ok, %{document | snapshot: History.merge_content(document.snapshot, updates)}}
    end
  end

  @doc "Same as `get_document!/1`, `nil` for a document deleted for good."
  def fetch_document(id), do: if(document = Repo.get(Document, id), do: with_content(document))

  @doc "Lightweight metadata (`id`, `title`, `deleted_at`) without loading the snapshot."
  def get_metadata(id) do
    Repo.one(
      from d in Document, where: d.id == ^id, select: struct(d, [:id, :title, :deleted_at])
    )
  end

  defp with_content(document), do: %{document | snapshot: History.content(document)}

  ## Writing

  def create_document(user, attrs \\ %{}) do
    with {:ok, document} <-
           %Document{owner_id: user.id} |> Document.changeset(attrs) |> Repo.insert() do
      if document.title, do: SearchIndex.changed(document.id)
      {:ok, document}
    end
  end

  @doc """
  Creates a document from the full Yjs state of its content, e.g. a file
  converted by BlockNote in the browser. The state is checked by applying it,
  and its excerpt saved along. `file_ids` are the files `user` uploaded for
  it beforehand, its images, put into it (see `Padocs.Files.attach/3`).

  ## Options

    * `:parent_id` - the document it goes under, after its other
      sub-documents, which `user` must be able to write (else `{:error,
      :forbidden}`); at the root by default
    * `:tags` - the labels of its tags (see `add_tag/3`), those not valid
      left out
    * `:id` - its id, chosen beforehand, as for the documents of an archive
      whose links to each other are written before they are created
  """
  def import_document(user, title, snapshot, file_ids \\ [], opts \\ []) do
    doc = Yex.Doc.new()

    title =
      if is_binary(title), do: String.slice(title, 0, Document.max_title_length()), else: title

    changeset =
      %Document{id: opts[:id], owner_id: user.id}
      |> Document.changeset(%{title: title})
      |> Changeset.put_change(:snapshot, snapshot)

    cond do
      not is_binary(snapshot) ->
        {:error,
         Changeset.add_error(changeset, :snapshot, dgettext_noop("errors", "unreadable content"))}

      byte_size(snapshot) > @max_import_bytes ->
        {:error,
         Changeset.add_error(changeset, :snapshot, dgettext_noop("errors", "content too large"))}

      Yex.apply_update(doc, snapshot) == :ok ->
        changeset = Changeset.put_change(changeset, :excerpt, Body.excerpt(doc))
        prepared_tags = Tags.prepare_tags(Keyword.get(opts, :tags, []))
        insert_import(changeset, user, snapshot, file_ids, prepared_tags, opts)

      true ->
        {:error,
         Changeset.add_error(changeset, :snapshot, dgettext_noop("errors", "unreadable content"))}
    end
  end

  defp insert_import(changeset, user, snapshot, file_ids, prepared_tags, opts) do
    Repo.transact(fn ->
      with {:ok, changeset} <- put_parent(changeset, user, opts[:parent_id]),
           {:ok, document} <- Repo.insert(changeset) do
        # Its first update, the start of its history; folded into the
        # snapshot.
        update =
          Repo.insert!(%Update{
            document_id: document.id,
            data: snapshot,
            started_at: document.inserted_at,
            ended_at: document.inserted_at
          })

        Repo.update_all(from(d in Document, where: d.id == ^document.id),
          set: [snapshot_update_id: update.id]
        )

        with :ok <- FileStore.attach(user, file_ids, document.id) do
          Tags.insert_prepared_tags_in_tx(document.id, prepared_tags)
          {:ok, %{document | snapshot_update_id: update.id}}
        end
      end
    end)
    |> tap(fn
      {:ok, document} -> SearchIndex.changed(document.id)
      _ -> :ok
    end)
  end

  # Under the document of `parent_id`, after its sub-documents.
  defp put_parent(changeset, _user, nil), do: {:ok, changeset}

  defp put_parent(changeset, user, parent_id) do
    Queries.authorized(user, parent_id, :write, fn parent ->
      last =
        Repo.one(from d in Document, where: d.parent_id == ^parent.id, select: max(d.position))

      {:ok,
       changeset
       |> Changeset.put_change(:parent_id, parent.id)
       |> Changeset.put_change(:position, (last || -1) + 1)}
    end)
  end

  @doc """
  Renames a document that `user` can write: owner or editor.
  `{:document_renamed, document_id, title, at}` is broadcast on
  `YPersistence.topic/1`, for the other pages showing it.
  """
  def rename_document(user, %Document{id: id}, title) when is_binary(title) do
    if Document.changeset(%Document{}, %{title: title}).valid? and
         String.length(title) <= Document.max_title_length() do
      result =
        Queries.authorized(user, id, :write, fn document ->
          now = DateTime.utc_now()

          Repo.update_all(from(d in Document, where: d.id == ^id),
            set: [title: title, updated_at: now]
          )

          {:ok, %{document | title: title, updated_at: now}}
        end)

      with {:ok, document} <- result do
        SearchIndex.changed(id)

        Phoenix.PubSub.broadcast(
          Padocs.PubSub,
          YPersistence.topic(id),
          {:document_renamed, id, title, document.updated_at}
        )

        {:ok, document}
      end
    else
      {:error, :too_long}
    end
  end

  ## History

  @doc """
  The points of the history of the document of `id`, if `user` can read it,
  the last first (see `History.versions/2`): `{:ok, versions}`, or
  `{:error, :forbidden}`.
  """
  def list_versions(user, id) do
    Queries.authorized_read(user, id, :read, fn document ->
      {:ok, History.versions(document.id)}
    end)
  end

  @doc """
  The full Yjs state of the document of `id` at the point of its history
  `version_id` (see `list_versions/2`), if `user` can read it: `{:ok, state}`,
  `{:error, :not_found}` for a point merged since into a later one, or
  `{:error, :forbidden}`.
  """
  def version_state(user, id, version_id) do
    with {:ok, updates} <-
           Queries.authorized_read(user, id, :read, fn document ->
             case History.updates_through(document.id, version_id) do
               nil -> {:error, :not_found}
               updates -> {:ok, updates}
             end
           end) do
      {:ok, History.replay_updates(updates)}
    end
  end
end
