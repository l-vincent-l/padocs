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

  The owner can also give a document a public link (see
  `enable_public_link/2`): anyone with it reads the document, without an
  account, but not its sub-documents.

  A change of a member's role or of the public link is broadcast on
  `members_topic/1`, a rename or a
  change of tags on `Padocs.Document.YPersistence.topic/1`, a move on
  `Padocs.Document.YPersistence.documents_topic/0`.
  """
  import Ecto.Query
  # The messages of the changesets, translated where shown (see
  # PadocsWeb.CoreComponents.translate_error/1)
  use Gettext, backend: PadocsWeb.Gettext

  alias Ecto.Changeset
  alias Padocs.Accounts
  alias Padocs.Accounts.User
  alias Padocs.Files

  alias Padocs.Document.{
    Body,
    Document,
    History,
    Membership,
    Policy,
    SearchIndex,
    Tag,
    TagDocument,
    TagSearch,
    Update,
    Visit,
    YPersistence
  }

  alias Padocs.SqliteRepo, as: Repo

  # Largest Yjs state an import accepts.
  @max_import_bytes 5_000_000

  # Read without their snapshot, which only the editor loads.
  @fields [
    :id,
    :title,
    :excerpt,
    :owner_id,
    :parent_id,
    :position,
    :deleted_at,
    :inserted_at,
    :updated_at
  ]

  # The roles, as ranks: the best is the highest.
  @ranks %{owner: 3, editor: 2, viewer: 1}

  ## Reading

  # The documents `user` can read, each with `user`'s best `rank` on it (see
  # @ranks), as `:access`. Not those in the trash: a document goes there with
  # its sub-documents, so none inherits an access from one there.
  defp readable_by(user) do
    from d in Document,
      as: :document,
      join: a in subquery(ranks(user)),
      as: :access,
      on: a.id == d.id,
      where: is_nil(d.deleted_at)
  end

  # The documents `user` can access: those they own or are a member of, and
  # their descendants, which inherit the access. `%{id, rank}`, the best rank
  # for each.
  defp ranks(user) do
    owned = from d in Document, where: d.owner_id == ^user.id, select: %{id: d.id, rank: 3}

    shared =
      from m in Membership,
        where: m.user_id == ^user.id,
        select: %{
          id: m.document_id,
          rank: fragment("CASE ? WHEN 'editor' THEN 2 ELSE 1 END", m.role)
        }

    inherited =
      from d in Document,
        join: a in "accesses",
        on: d.parent_id == a.id,
        select: %{id: d.id, rank: a.rank}

    from(a in "accesses", group_by: a.id, select: %{id: a.id, rank: max(a.rank)})
    |> recursive_ctes(true)
    |> with_cte("accesses", as: ^(owned |> union_all(^shared) |> union_all(^inherited)))
  end

  defp role(rank), do: Enum.find_value(@ranks, fn {role, r} -> r == rank && role end)

  @doc "The documents `user` can read, last updated first, with their `role` on each."
  def list_documents(user) do
    readable_by(user)
    |> order_by(desc: :updated_at)
    |> with_roles()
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
    |> readable(user)
    |> role_up(user)
    |> Repo.all()
    |> Enum.map(fn {document, rank} -> %{document | role: role(rank)} end)
  end

  @doc """
  The documents `user` owns, last updated first, at most `limit` (`nil`: all).
  Without the accesses' query: they read all those they own.
  """
  def list_own_documents(user, limit \\ nil) do
    from(d in Document,
      where: d.owner_id == ^user.id and is_nil(d.deleted_at),
      order_by: [desc: d.updated_at],
      select: struct(d, @fields)
    )
    |> limited(limit)
    |> Repo.all()
    |> Enum.map(&%{&1 | role: :owner})
  end

  @doc """
  The documents of others that `user` can read, shared with them or with one
  of their parents, last updated first, at most `limit` (`nil`: all).
  """
  def list_shared_documents(user, limit \\ nil) do
    readable_by(user)
    |> where([document: d], d.owner_id != ^user.id)
    |> order_by(desc: :updated_at)
    |> limited(limit)
    |> with_roles()
  end

  defp limited(query, nil), do: query
  defp limited(query, limit), do: limit(query, ^limit)

  @doc """
  The sub-documents of `parents`, documents `user` can read with their `role`
  on each. Each with its `role`, and `has_children`, whether it has
  sub-documents itself.

  Without the accesses' query, whose cost grows with all the documents the
  user can read: a sub-document inherits the accesses of its parent, so its
  role is the best of its parent's, its owner's and its member's.
  """
  def list_children(_user, []), do: []

  def list_children(user, parents) do
    ranks = Map.new(parents, &{&1.id, @ranks[&1.role]})

    from(d in Document,
      as: :document,
      left_join: m in Membership,
      on: m.document_id == d.id and m.user_id == ^user.id,
      where: d.parent_id in ^Map.keys(ranks) and is_nil(d.deleted_at),
      select:
        {struct(d, @fields), m.role,
         exists(
           from c in Document,
             where: c.parent_id == parent_as(:document).id and is_nil(c.deleted_at),
             select: 1
         )}
    )
    |> Repo.all()
    |> Enum.map(fn {document, member_role, has_children} ->
      rank =
        Enum.max([
          ranks[document.parent_id],
          if(document.owner_id == user.id, do: @ranks.owner, else: 0),
          if(member_role, do: @ranks[member_role], else: 0)
        ])

      %{document | role: role(rank), has_children: has_children in [true, 1]}
    end)
  end

  # The documents of `query`, each with the reader's `role` on it.
  defp with_roles(query) do
    query
    |> select([document: d, access: a], {struct(d, @fields), a.rank})
    |> Repo.all()
    |> Enum.map(fn {document, rank} -> %{document | role: role(rank)} end)
  end

  @doc """
  Keeps, of `query`, the documents bound as `:document` that `user` can
  read: not in the trash, and owned by them or shared with them, or one of
  their ancestors. Each one's ancestors are walked up, rather than all the
  accesses of `user` listed as `readable_by/1` does: for queries stopping
  at a few documents, e.g. the best matches of a search.
  """
  def readable(query, user) do
    where(
      query,
      [document: d],
      is_nil(d.deleted_at) and
        fragment(
          """
          EXISTS (
            WITH RECURSIVE up(id, parent_id, owner_id) AS (
              SELECT ?, ?, ?
              UNION ALL
              SELECT p.id, p.parent_id, p.owner_id FROM documents AS p JOIN up ON p.id = up.parent_id
            )
            SELECT 1 FROM up
            WHERE up.owner_id = ?
              OR EXISTS (SELECT 1 FROM memberships AS m WHERE m.document_id = up.id AND m.user_id = ?)
          )
          """,
          d.id,
          d.parent_id,
          d.owner_id,
          ^user.id,
          ^user.id
        )
    )
  end

  # Selects `{document, rank}` for the document bound as `:document`, walking up
  # its ancestors rather than listing all documents `user` can read.
  defp role_up(query, user, fields \\ @fields) do
    select(
      query,
      [document: d],
      {struct(d, ^fields),
       fragment(
         """
         (
           WITH RECURSIVE up(id, parent_id, owner_id) AS (
             SELECT ?, ?, ?
             UNION ALL
             SELECT p.id, p.parent_id, p.owner_id FROM documents AS p JOIN up ON p.id = up.parent_id
           )
           SELECT max(
             CASE
               WHEN up.owner_id = ? THEN 3
               ELSE (SELECT CASE m.role WHEN 'editor' THEN 2 WHEN 'viewer' THEN 1 END
                     FROM memberships AS m WHERE m.document_id = up.id AND m.user_id = ?)
             END
           ) FROM up
         )
         """,
         d.id,
         d.parent_id,
         d.owner_id,
         ^user.id,
         ^user.id
       )}
    )
  end

  @doc "The fields of a document read to list it: not its content."
  def listed_fields, do: @fields

  @doc "The ids of all the documents, those in the trash included, for the search index."
  def list_document_ids, do: Repo.all(from d in Document, select: d.id)

  @doc """
  Among `ids`, the documents, those in the trash included, with the text of
  their body: `{document, text}`. For the search index (see
  `Padocs.Document.Search`).
  """
  def list_documents_with_text([]), do: []

  def list_documents_with_text(ids) do
    documents =
      from(d in Document,
        where: d.id in ^ids,
        select: struct(d, [:snapshot, :snapshot_update_id | @fields])
      )
      |> Repo.all()

    contents = History.contents(documents)

    for document <- documents,
        do: {%{document | snapshot: nil}, body(contents[document.id], :text)}
  end

  @doc """
  The document of `id`, if `user` can read it, with their `role` on it:
  `{:ok, document}` or `{:error, :not_found}`.
  """
  def get_document(id, user) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {document, rank} when is_integer(rank) <-
           from(d in Document, as: :document, where: d.id == ^id and is_nil(d.deleted_at))
           |> role_up(user)
           |> Repo.one() do
      {:ok, %{document | role: role(rank)}}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  The ancestors of `document` that `user` can read, from the root down to its
  parent, with their `role`.
  """
  def list_ancestors(%Document{parent_id: nil}, _user), do: []

  def list_ancestors(%Document{parent_id: parent_id}, user) do
    first =
      from d in Document,
        where: d.id == ^parent_id,
        select: %{id: d.id, parent_id: d.parent_id, depth: 0}

    next =
      from d in Document,
        join: c in "ancestors",
        on: d.id == c.parent_id,
        select: %{id: d.id, parent_id: d.parent_id, depth: c.depth + 1}

    from(c in "ancestors",
      join: d in Document,
      on: d.id == c.id,
      left_join: m in Membership,
      on: m.document_id == d.id and m.user_id == ^user.id,
      order_by: [desc: c.depth],
      select: {struct(d, @fields), m.role}
    )
    |> recursive_ctes(true)
    |> with_cte("ancestors", as: ^union_all(first, ^next))
    |> Repo.all()
    |> Enum.flat_map_reduce(0, fn {document, member_role}, parent_rank ->
      rank =
        Enum.max([
          parent_rank,
          if(document.owner_id == user.id, do: @ranks.owner, else: 0),
          if(member_role, do: @ranks[member_role], else: 0)
        ])

      if rank > 0 and is_nil(document.deleted_at),
        do: {[%{document | role: role(rank)}], rank},
        else: {[], rank}
    end)
    |> elem(0)
  end

  # The ids of the document of `id` and of its descendants.
  defp subtree_ids(id) do
    first = from d in Document, where: d.id == ^id, select: %{id: d.id}

    next =
      from d in Document,
        join: s in "subtree",
        on: d.parent_id == s.id,
        select: %{id: d.id}

    from(s in "subtree", select: s.id)
    |> recursive_ctes(true)
    |> with_cte("subtree", as: ^union_all(first, ^next))
    |> Repo.all()
  end

  @doc "Whether the document of `id` has sub-documents."
  def has_children?(id), do: Repo.exists?(from d in Document, where: d.parent_id == ^id)

  @doc """
  The roles on the document of `id`, those it has and those it inherits from
  its ancestors: `{:ok, roles}`, `roles` giving the best role of each user's
  id, or `:error` for an unknown document.
  """
  def access_rights(id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         chain when chain != [] <- chain(id) do
      owners = for {owner_id, _user_id, _role} <- chain, do: {owner_id, @ranks.owner}

      members =
        for {_owner_id, user_id, role} <- chain, user_id, do: {user_id, @ranks[role]}

      roles =
        (owners ++ members)
        |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
        |> Map.new(fn {user_id, ranks} -> {user_id, role(Enum.max(ranks))} end)

      {:ok, roles}
    else
      _ -> :error
    end
  end

  # The document of `id` and its ancestors: `{owner_id, member_id, role}` for
  # each of their members, `{owner_id, nil, nil}` for one without members.
  # Nothing for a document in the trash, which nobody reads.
  defp chain(id) do
    first =
      from d in Document,
        where: d.id == ^id and is_nil(d.deleted_at),
        select: %{id: d.id, parent_id: d.parent_id}

    next =
      from d in Document,
        join: c in "chain",
        on: d.id == c.parent_id,
        select: %{id: d.id, parent_id: d.parent_id}

    from(c in "chain",
      join: d in Document,
      on: d.id == c.id,
      left_join: m in Membership,
      on: m.document_id == d.id,
      select: {d.owner_id, m.user_id, m.role}
    )
    |> recursive_ctes(true)
    |> with_cte("chain", as: ^union_all(first, ^next))
    |> Repo.all()
  end

  @doc """
  PubSub topic on which `{:member_changed, document_id, user_id, role}` is
  broadcast when the role of a user on a document changed: a member added,
  changed or removed, on it or one of its ancestors. `role` is the user's
  role on it now, `nil` without access.

  `{:public_link_changed, document_id, token}` is broadcast there when its
  public link is given, changed or removed (`token` is then `nil`).

  `{:access_reloaded, document_id}` is broadcast there when all the roles may
  have changed: the document put in the trash, where it has none, or
  restored. They are read again with `access_rights/1` and `public_token/1`.
  """
  def members_topic(document_id), do: "document_members:#{document_id}"

  defp broadcast_access_reloaded(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      members_topic(document_id),
      {:access_reloaded, document_id}
    )
  end

  # Broadcast for the document of `document_id` and its descendants, which
  # inherit the change; not those in the trash, which keep no role (ranks/1
  # ignores the trash).
  defp broadcast_member_changed(document_id, user_id) do
    case subtree_ids(document_id) do
      [] ->
        :ok

      subtree ->
        ids =
          Repo.all(
            from d in Document,
              where: d.id in ^subtree and is_nil(d.deleted_at),
              select: d.id
          )

        ranks = user_ranks(user_id, ids)
        for id <- ids, do: broadcast_role(id, user_id, role(ranks[id]))
        :ok
    end
  end

  defp broadcast_role(document_id, user_id, role) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      members_topic(document_id),
      {:member_changed, document_id, user_id, role}
    )
  end

  # The best rank of the user of `user_id` on each of the documents of `ids`
  # they can access.
  defp user_ranks(_user_id, []), do: %{}

  defp user_ranks(user_id, ids) do
    Repo.all(
      from a in subquery(ranks(%User{id: user_id})),
        where: a.id in ^ids,
        select: {a.id, a.rank}
    )
    |> Map.new()
  end

  # Runs `fun` if `user` may do `action` on the document of `id`, in the same
  # write transaction as the reading of their role.
  defp authorized(id, user, action, fun) do
    Repo.transact(fn -> check_authorized(id, user, action, fun) end)
  end

  # Same in a deferred read-only transaction: SQLite and libSQL give a
  # consistent snapshot across the role check and `fun`'s reads without
  # acquiring SQLite's write lock.
  defp authorized_read(id, user, action, fun) do
    Repo.transact(fn -> check_authorized(id, user, action, fun) end, mode: :deferred)
  end

  defp check_authorized(id, user, action, fun) do
    case get_document(id, user) do
      {:ok, document} ->
        if Policy.can?(document.role, action), do: fun.(document), else: {:error, :forbidden}

      {:error, _} ->
        {:error, :forbidden}
    end
  end

  @doc """
  The document `user` opened last (see `opened/2`) if they can still read it,
  else the one last updated, else `nil`.
  """
  def last_opened(user) do
    last_id = Repo.one(from u in User, where: u.id == ^user.id, select: u.last_document_id)

    case last_id && get_document(last_id, user) do
      {:ok, document} ->
        %{document | role: nil}

      _ ->
        readable_by(user)
        |> order_by([document: d], desc: d.updated_at)
        |> limit(1)
        |> select([document: d], struct(d, @fields))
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

  @doc "Same as `get_document!/1`, `nil` for a document deleted for good."
  def fetch_document(id), do: if(document = Repo.get(Document, id), do: with_content(document))

  @doc "Lightweight metadata (`id`, `title`, `deleted_at`) without loading the snapshot."
  def get_metadata(id) do
    Repo.one(
      from d in Document, where: d.id == ^id, select: struct(d, [:id, :title, :deleted_at])
    )
  end

  defp with_content(document), do: %{document | snapshot: History.content(document)}

  @doc "The body of a document as Markdown, from its saved snapshot."
  def markdown(%Document{snapshot: snapshot}), do: body(snapshot, :markdown)

  @doc """
  A document as a Typst file, its title above its body, from its saved
  snapshot (see `YexBlockNote.to_typst/2`), in the language `lang` (`"fr"`
  or `"en"`): its hyphenation and quotes, the names of its files.
  """
  def typst(%Document{snapshot: snapshot, title: title}, lang \\ "fr"),
    do: body(snapshot, {:typst, title: title, lang: lang})

  @doc """
  The name of a file exported from a document, without extension: its title
  without the characters file systems refuse, nor runs of spaces.
  """
  def export_filename(%{title: title}) do
    case title && title |> String.replace(~r{[/\\:*?"<>|\x00-\x1f\s]+}, " ") |> String.trim() do
      blank when blank in [nil, ""] -> gettext("Untitled")
      name -> String.slice(name, 0, 120)
    end
  end

  @doc """
  A document as a PDF, compiled from `typst/2` in `lang`: `{:ok, pdf}`, or
  `{:error, reason}`.
  """
  def pdf(%Document{} = document, lang \\ "fr") do
    # Typst.render_to_pdf/3 runs its markup through EEx first: a `<%` written
    # in a document must stay text, not become Elixir code.
    markup = document |> typst(lang) |> String.replace("<%", "<%%")

    # Typst can read the files under its root directory: an empty one.
    root = Path.join(System.tmp_dir!(), "padocs-typst-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    try do
      Typst.render_to_pdf(markup, [], root_dir: root)
    after
      File.rm_rf(root)
    end
  end

  # While the document is being edited, it can miss the changes of the last
  # seconds (see YPersistence).
  defp body(snapshot, format) do
    doc = Yex.Doc.new()
    if snapshot, do: Yex.apply_update(doc, snapshot)

    case format do
      :markdown -> Body.to_markdown(doc)
      :text -> Body.text(doc)
      {:typst, opts} -> Body.to_typst(doc, opts)
    end
  end

  ## Writing

  def create_document(user, attrs \\ %{}) do
    with {:ok, document} <-
           %Document{owner_id: user.id} |> Changeset.cast(attrs, [:title]) |> Repo.insert() do
      if document.title, do: SearchIndex.changed(document.id)
      {:ok, document}
    end
  end

  @doc """
  Creates a sub-document of the document of `parent_id`, which `user` must be
  able to write. `user` owns it; the accesses to the parent apply to it.
  """
  def create_sub_document(parent_id, user) do
    authorized(parent_id, user, :write, fn parent ->
      # after the other sub-documents
      last =
        Repo.one(from d in Document, where: d.parent_id == ^parent.id, select: max(d.position))

      with {:ok, document} <-
             Repo.insert(%Document{
               owner_id: user.id,
               parent_id: parent.id,
               position: (last || -1) + 1
             }) do
        {:ok, %{document | role: :owner}}
      end
    end)
  end

  @doc """
  Puts the document of `id` just before or after (`place`, `:before` or
  `:after`) the document of `sibling_id`, among the sub-documents of the
  latter's parent: `{:ok, document}`.

  Under the same parent, the accesses do not change: `user` must be able to
  write the parent. Under another, it is a move (see `move_document/4`).
  Documents at the root have no order (`{:error, :forbidden}`).
  """
  def place_document(id, sibling_id, place, user) when place in [:before, :after] do
    result =
      Repo.transact(fn ->
        with {:ok, sibling} <- get_document(sibling_id, user),
             {:ok, document} <- get_document(id, user),
             parent_id when not is_nil(parent_id) <- sibling.parent_id,
             false <- sibling.id == document.id do
          if document.parent_id == parent_id do
            reorder_document_in_tx(document, parent_id, sibling.id, place, user)
          else
            move_document_in_tx(document, parent_id, user, {:sibling, sibling.id, place})
          end
        else
          {:error, _} -> {:error, :not_found}
          _ -> {:error, :forbidden}
        end
      end)

    case result do
      {:ok, {:reordered, document, parent_id, ids}} ->
        broadcast_children(parent_id, ids)
        {:ok, document}

      {:ok, {:moved, document, changes, children}} ->
        broadcast_move(document, changes, children)
        {:ok, document}

      error ->
        error
    end
  end

  defp sibling_index(parent_id, document_id, sibling_id, place) do
    others = parent_id |> children_ids() |> List.delete(document_id)

    case Enum.find_index(others, &(&1 == sibling_id)) do
      nil -> {:error, :not_found}
      pos -> {:ok, pos + if(place == :before, do: 0, else: 1), others}
    end
  end

  defp reorder_document_in_tx(document, parent_id, sibling_id, place, user) do
    with {:ok, parent} <- get_document(parent_id, user),
         true <- Policy.can?(parent.role, :write),
         {:ok, index, others} <- sibling_index(parent_id, document.id, sibling_id, place) do
      ids = put_position(parent_id, document.id, index, others)

      {:ok,
       {:reordered, %{document | position: Enum.find_index(ids, &(&1 == document.id))}, parent_id,
        ids}}
    else
      {:error, :not_found} -> {:error, :not_found}
      _ -> {:error, :forbidden}
    end
  end

  # The ids of the sub-documents of the document of `parent_id`, in their
  # order: by position, then, for those without, by creation.
  defp children_ids(parent_id) do
    Repo.all(
      from d in Document,
        where: d.parent_id == ^parent_id,
        order_by: [
          asc: fragment("coalesce(?, 2147483647)", d.position),
          asc: d.inserted_at,
          asc: d.id
        ],
        select: d.id
    )
  end

  # Puts the document of `id` at `index` among the sub-documents of the
  # document of `parent_id` (at their end for `nil`), and numbers them again
  # from 0. Their ids, in order. Documents at the root have no order.
  defp put_position(nil, _id, _index, _others), do: []

  defp put_position(parent_id, id, index, others) do
    others = others || parent_id |> children_ids() |> List.delete(id)
    ids = List.insert_at(others, min(max(index || length(others), 0), length(others)), id)

    for chunk <- ids |> Enum.with_index() |> Enum.chunk_every(500) do
      cases = Enum.map_join(chunk, " ", fn _ -> "WHEN ? THEN ?" end)
      placeholders = Enum.map_join(chunk, ", ", fn _ -> "?" end)

      case_params = Enum.flat_map(chunk, fn {child, pos} -> [child, pos] end)
      in_params = Enum.map(chunk, &elem(&1, 0))

      Repo.query!(
        "UPDATE documents SET position = CASE id #{cases} END WHERE parent_id = ? AND id IN (#{placeholders})",
        case_params ++ [parent_id | in_params]
      )
    end

    ids
  end

  # The pages showing them follow the new order (see documents_topic/0).
  defp broadcast_children(nil, _ids), do: :ok

  defp broadcast_children(parent_id, ids) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      YPersistence.documents_topic(),
      {:children_reordered, parent_id, ids}
    )
  end

  @doc """
  Moves the document of `id` under the document of `parent_id`, or to the
  root for `nil`. It then inherits the accesses of its new parent instead of
  the old one's, as do its descendants.

  `user` must be able to share the document and to write the new parent. To
  the root, they must own it: an owner by inheritance would lose it. A
  document cannot go under itself or one of its descendants (`:cycle`).

  The roles changed by the move are broadcast on `members_topic/1`, and
  `{:document_moved, id, parent_id}` on `YPersistence.documents_topic/0`.

  It goes at `position` among the sub-documents of its new parent, at their
  end for `nil`; `{:children_reordered, parent_id, ids}` is then broadcast
  there too, `ids` those sub-documents in order.
  """
  def move_document(id, parent_id, user, position \\ nil) do
    result =
      authorized(id, user, :share, fn document ->
        move_document_in_tx(document, parent_id, user, position)
      end)

    with {:ok, {:moved, document, changes, children}} <- result do
      broadcast_move(document, changes, children)
      {:ok, document}
    end
  end

  defp move_document_in_tx(document, parent_id, user, position) do
    if Policy.can?(document.role, :share) do
      ids = subtree_ids(document.id)

      with {:ok, parent_id} <- destination(document, parent_id, ids, user),
           {:ok, index, others} <- resolve_position(parent_id, document.id, position) do
        # Only the users with a role on the old or new parent can see theirs
        # change, on the live documents moved.
        live_ids =
          Repo.all(from d in Document, where: d.id in ^ids and is_nil(d.deleted_at), select: d.id)

        users = Enum.uniq(parent_users(document.parent_id) ++ parent_users(parent_id))
        before = Map.new(users, &{&1, user_ranks(&1, live_ids)})

        Repo.update_all(from(d in Document, where: d.id == ^document.id),
          set: [parent_id: parent_id]
        )

        children = put_position(parent_id, document.id, index, others)

        changes =
          for user_id <- users,
              now = user_ranks(user_id, live_ids),
              id <- live_ids,
              now[id] != before[user_id][id],
              do: {id, user_id, role(now[id])}

        position = Enum.find_index(children, &(&1 == document.id))
        {:ok, {:moved, %{document | parent_id: parent_id, position: position}, changes, children}}
      end
    else
      {:error, :forbidden}
    end
  end

  defp resolve_position(parent_id, document_id, {:sibling, sibling_id, place}),
    do: sibling_index(parent_id, document_id, sibling_id, place)

  defp resolve_position(_parent_id, _document_id, position), do: {:ok, position, nil}

  defp broadcast_move(document, changes, children) do
    for {id, user_id, role} <- changes, do: broadcast_role(id, user_id, role)
    broadcast_children(document.parent_id, children)

    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      YPersistence.documents_topic(),
      {:document_moved, document.id, document.parent_id}
    )
  end

  defp destination(%Document{owner_id: owner_id}, nil, _ids, %{id: owner_id}), do: {:ok, nil}
  defp destination(_document, nil, _ids, _user), do: {:error, :forbidden}

  defp destination(_document, parent_id, ids, user) do
    with {:ok, parent_id} <- Ecto.UUID.cast(parent_id),
         false <- parent_id in ids,
         {:ok, parent} <- get_document(parent_id, user),
         true <- Policy.can?(parent.role, :write) do
      {:ok, parent_id}
    else
      true -> {:error, :cycle}
      _ -> {:error, :forbidden}
    end
  end

  # The ids of the users with a role on the document of `id`, inherited or not.
  defp parent_users(nil), do: []

  defp parent_users(id) do
    case access_rights(id) do
      {:ok, roles} -> Map.keys(roles)
      :error -> []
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

    changeset =
      %Document{id: opts[:id], owner_id: user.id}
      |> Changeset.cast(%{title: title}, [:title])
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

        with {:ok, document} <- insert_import(changeset, user, snapshot, file_ids, opts) do
          for label <- Keyword.get(opts, :tags, []), do: add_tag(document.id, user, label)
          {:ok, document}
        end

      true ->
        {:error,
         Changeset.add_error(changeset, :snapshot, dgettext_noop("errors", "unreadable content"))}
    end
  end

  defp insert_import(changeset, user, snapshot, file_ids, opts) do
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

        Files.attach(user, file_ids, document.id)
        {:ok, %{document | snapshot_update_id: update.id}}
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
    authorized(parent_id, user, :write, fn parent ->
      last =
        Repo.one(from d in Document, where: d.parent_id == ^parent.id, select: max(d.position))

      {:ok,
       changeset
       |> Changeset.put_change(:parent_id, parent.id)
       |> Changeset.put_change(:position, (last || -1) + 1)}
    end)
  end

  @max_title_length 500

  @doc """
  Renames a document that `user` can write: owner or editor.
  `{:document_renamed, document_id, title, at}` is broadcast on
  `YPersistence.topic/1`, for the other pages showing it.
  """
  def rename_document(%Document{id: id}, user, title) when is_binary(title) do
    if String.length(title) > @max_title_length do
      {:error, :too_long}
    else
      result =
        authorized(id, user, :write, fn document ->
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
    end
  end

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
            {:ok, deleted} = delete_document_in_tx(id)
            {:ok, {:deleted, deleted}}

          {:found, title} when is_binary(title) ->
            if String.trim(title) == "" do
              {:ok, deleted} = delete_document_in_tx(id)
              {:ok, {:deleted, deleted}}
            else
              {:ok, :skipped}
            end

          nil ->
            {:ok, :skipped}
        end
      end)

    case result do
      {:ok, {:deleted, deleted}} ->
        finalize_delete(deleted)
        :deleted

      {:ok, :skipped} ->
        :skipped
    end
  end

  defp delete_document_in_tx(id) do
    ids = subtree_ids(id)
    file_ids = Files.list_ids(ids)
    Repo.delete_all(from d in Document, where: d.id == ^id)
    delete_unused_tags()
    {:ok, {ids, file_ids}}
  end

  defp finalize_delete({ids, file_ids}) do
    Files.delete_stored(file_ids)
    Enum.each(ids, &SearchIndex.changed/1)
    :ok
  end

  ## History

  @doc """
  The points of the history of the document of `id`, if `user` can read it,
  the last first (see `History.versions/2`): `{:ok, versions}`, or
  `{:error, :forbidden}`.
  """
  def list_versions(id, user) do
    authorized_read(id, user, :read, fn document -> {:ok, History.versions(document.id)} end)
  end

  @doc """
  The full Yjs state of the document of `id` at the point of its history
  `version_id` (see `list_versions/2`), if `user` can read it: `{:ok, state}`,
  `{:error, :not_found}` for a point merged since into a later one, or
  `{:error, :forbidden}`.
  """
  def version_state(id, version_id, user) do
    with {:ok, updates} <-
           authorized_read(id, user, :read, fn document ->
             case History.updates_through(document.id, version_id) do
               nil -> {:error, :not_found}
               updates -> {:ok, updates}
             end
           end) do
      {:ok, History.replay_updates(updates)}
    end
  end

  ## Trash

  @doc """
  Puts the document of `id` in the trash, with those of its sub-documents not
  there yet, if `user` can share it (its owner, maybe by inheritance). Nobody
  reads them then. `{:document_deleted, id}` is broadcast on
  `YPersistence.documents_topic/0` for each, for the pages showing them.
  """
  def trash_document(id, user) do
    now = DateTime.utc_now()

    result =
      authorized(id, user, :share, fn document ->
        ids = subtree_ids(document.id)

        {_, trashed} =
          Repo.update_all(
            from(d in Document,
              where: d.id in ^ids and is_nil(d.deleted_at),
              select: d.id
            ),
            set: [deleted_at: now, deleted_by_id: user.id]
          )

        {:ok, trashed}
      end)

    with {:ok, trashed} <- result do
      for id <- trashed do
        # Their DocServers, if running, drop all the roles: the clients leave
        broadcast_access_reloaded(id)

        Phoenix.PubSub.broadcast(
          Padocs.PubSub,
          YPersistence.documents_topic(),
          {:document_deleted, id}
        )
      end

      :ok
    end
  end

  # The documents in the trash `user` can restore or delete for good: those
  # they are the owner of now, maybe by inheritance (ranks/1 ignores the
  # trash), as was needed to put them there. Not by having deleted them: they
  # may since have lost that right, e.g. the document moved away. Only those
  # deleted with none of their parents, the others going with them.
  defp trash(user) do
    from d in Document,
      as: :document,
      join: a in subquery(ranks(user)),
      on: a.id == d.id and a.rank == ^@ranks.owner,
      left_join: p in Document,
      on: p.id == d.parent_id,
      where: not is_nil(d.deleted_at) and is_nil(p.deleted_at)
  end

  @doc """
  The documents in `user`'s trash, the last deleted first: those they own now,
  maybe by inheritance.
  """
  def list_trash(user) do
    trash(user)
    |> order_by([document: d], desc: d.deleted_at)
    |> select([document: d], struct(d, @fields))
    |> Repo.all()
  end

  @doc """
  Takes the document of `id` out of `user`'s trash, with the sub-documents
  deleted along with it. `{:ok, document}`, or `{:error, :not_found}` for a
  document not in their trash.
  """
  def restore_document(id, user) do
    result =
      Repo.transact(fn ->
        with {:ok, document} <- in_trash(id, user) do
          ids = subtree_ids(document.id)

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
      for id <- restored, do: broadcast_access_reloaded(id)
      {:ok, document}
    end
  end

  @doc """
  Deletes for good the document of `id`, in `user`'s trash, with its
  sub-documents. `:ok`, or `{:error, :not_found}`.
  """
  def purge_document(id, user) do
    result =
      Repo.transact(fn ->
        with {:ok, document} <- in_trash(id, user) do
          delete_document_in_tx(document.id)
        end
      end)

    with {:ok, deleted} <- result do
      finalize_delete(deleted)
    end
  end

  @doc "Deletes for good the documents of `user`'s trash."
  def empty_trash(user) do
    for document <- list_trash(user), do: purge_document(document.id, user)
    :ok
  end

  # Checks ownership by walking up only `id`'s ancestors (`O(depth)`) rather
  # than recomputing `ranks/1` across the entire tree under the write lock.
  defp in_trash(id, user) do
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
             select: struct(d, @fields)
           )
           |> Repo.one() do
      {:ok, document}
    else
      _ -> {:error, :not_found}
    end
  end

  ## Members

  def change_share(attrs \\ %{}), do: Membership.share_changeset(%Membership{}, attrs)

  @doc """
  Shares a document that `owner` owns with the user of `attrs`' `email`, as
  `role`; changes the role of a member. Returns the member as listed by
  `list_members/2`.
  """
  def share_document(owner, document_id, attrs) do
    changeset = change_share(attrs)

    with {:ok, %{email: email, role: role}} <- Changeset.apply_action(changeset, :insert),
         {:ok, member} <-
           authorized(document_id, owner, :share, fn document ->
             with {:ok, user} <- member_user(changeset, email, owner, document) do
               %Membership{document_id: document.id, user_id: user.id, role: role}
               |> Repo.insert!(
                 on_conflict: [set: [role: role]],
                 conflict_target: [:document_id, :user_id]
               )

               {:ok, Enum.find(members(document.id), &(&1.user_id == user.id))}
             end
           end) do
      broadcast_member_changed(document_id, member.user_id)
      {:ok, member}
    end
  end

  defp member_user(changeset, email, owner, document) do
    case Accounts.get_user_by_email(email) do
      nil ->
        error(changeset, dgettext_noop("errors", "no account has this address"))

      %{id: id} when id == owner.id or id == document.owner_id ->
        error(changeset, dgettext_noop("errors", "this is the owner's address"))

      # Whoever registered an unconfirmed account may not own its address.
      %{confirmed_at: nil} ->
        error(
          changeset,
          dgettext_noop("errors", "this account has not confirmed its address yet")
        )

      user ->
        {:ok, user}
    end
  end

  defp error(changeset, message),
    do: {:error, %{Changeset.add_error(changeset, :email, message) | action: :insert}}

  @doc """
  The members of a document that `owner` owns: `%{id, user_id, email, role}`;
  none for another user.
  """
  def list_members(owner, document_id) do
    case authorized_read(document_id, owner, :share, &{:ok, members(&1.id)}) do
      {:ok, members} -> members
      {:error, _} -> []
    end
  end

  @doc """
  The accesses the document of `document_id` inherits from its ancestors, for
  `user` who can share it: `%{user_id, email, role, from}` for each user, by
  email, with their best role on an ancestor and the nearest ancestor giving
  it, `from`, `%{id, title}`. `from` is `nil` for an ancestor `user` cannot
  read, whose title they must not see.
  """
  def list_inherited_accesses(user, document_id) do
    case authorized_read(document_id, user, :share, &{:ok, inherited_accesses(&1, user)}) do
      {:ok, accesses} -> accesses
      {:error, _} -> []
    end
  end

  defp inherited_accesses(%Document{parent_id: nil}, _user), do: []

  defp inherited_accesses(%Document{parent_id: parent_id} = document, user) do
    first =
      from d in Document,
        where: d.id == ^parent_id,
        select: %{id: d.id, parent_id: d.parent_id, depth: 0}

    next =
      from d in Document,
        join: c in "ancestors",
        on: d.id == c.parent_id,
        select: %{id: d.id, parent_id: d.parent_id, depth: c.depth + 1}

    ancestors =
      from(c in "ancestors", join: d in Document, as: :ancestor, on: d.id == c.id)
      |> recursive_ctes(true)
      |> with_cte("ancestors", as: ^union_all(first, ^next))

    owners =
      ancestors
      |> join(:inner, [ancestor: d], u in User, on: u.id == d.owner_id)
      |> select([c, d, u], {u.id, u.email, ^@ranks.owner, c.depth, d.id, d.title})
      |> Repo.all()

    members =
      ancestors
      |> join(:inner, [ancestor: d], m in Membership, on: m.document_id == d.id)
      |> join(:inner, [c, d, m], u in User, on: u.id == m.user_id)
      |> select(
        [c, d, m, u],
        {u.id, u.email, fragment("CASE ? WHEN 'editor' THEN 2 ELSE 1 END", m.role), c.depth, d.id,
         d.title}
      )
      |> Repo.all()

    readable = MapSet.new(list_ancestors(document, user), & &1.id)

    (owners ++ members)
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.map(fn {user_id, accesses} ->
      # the best role, from the nearest ancestor
      {_, email, rank, _, id, title} =
        Enum.min_by(accesses, fn {_, _, rank, depth, _, _} -> {-rank, depth} end)

      from = if MapSet.member?(readable, id), do: %{id: id, title: title}
      %{user_id: user_id, email: email, role: role(rank), from: from}
    end)
    |> Enum.sort_by(& &1.email)
  end

  defp members(document_id) do
    Repo.all(
      from m in Membership,
        join: u in assoc(m, :user),
        where: m.document_id == ^document_id,
        order_by: u.email,
        select: %{id: m.id, user_id: u.id, email: u.email, role: m.role}
    )
  end

  @doc """
  Changes the role of a member of a document that `owner` owns: `role` is
  `"editor"` or `"viewer"`. Returns the member as listed by `list_members/2`.
  """
  def change_member_role(owner, membership_id, role) do
    result =
      with {:ok, membership_id} <- Ecto.UUID.cast(membership_id),
           {:ok, role} when not is_nil(role) <-
             Ecto.Type.cast(Membership.__schema__(:type, :role), role) do
        Repo.transact(fn ->
          with %Membership{} = membership <- Repo.get(Membership, membership_id),
               {:ok, document} <- get_document(membership.document_id, owner),
               true <- Policy.can?(document.role, :share) do
            {1, _} =
              Repo.update_all(from(m in Membership, where: m.id == ^membership.id),
                set: [role: role]
              )

            member = Enum.find(members(document.id), &(&1.id == membership.id))
            {:ok, {membership, member}}
          else
            _ -> {:error, :not_found}
          end
        end)
      else
        _ -> {:error, :not_found}
      end

    with {:ok, {membership, member}} <- result do
      broadcast_member_changed(membership.document_id, membership.user_id)
      {:ok, member}
    end
  end

  @doc "Removes a member of a document that `owner` owns."
  def remove_member(owner, membership_id) do
    result =
      with {:ok, membership_id} <- Ecto.UUID.cast(membership_id) do
        Repo.transact(fn ->
          with %Membership{} = membership <- Repo.get(Membership, membership_id),
               {:ok, document} <- get_document(membership.document_id, owner),
               true <- Policy.can?(document.role, :share) do
            Repo.delete_all(from m in Membership, where: m.id == ^membership.id)
            {:ok, membership}
          else
            _ -> {:error, :not_found}
          end
        end)
      else
        _ -> {:error, :not_found}
      end

    with {:ok, membership} <- result do
      broadcast_member_changed(membership.document_id, membership.user_id)
      :ok
    end
  end

  ## Public link

  @doc """
  The token of the public link of the document of `id`, `nil` without one:
  `{:ok, token}`, or `{:error, :forbidden}` unless `user` may share it.
  """
  def public_link_token(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {%Document{public_token: token}, rank} when is_integer(rank) <-
           from(d in Document, as: :document, where: d.id == ^id and is_nil(d.deleted_at))
           |> role_up(user, [:public_token])
           |> Repo.one(),
         true <- Policy.can?(role(rank), :share) do
      {:ok, token}
    else
      _ -> {:error, :forbidden}
    end
  end

  @doc """
  Gives the document of `id`, that `user` may share, a new public link,
  which anyone can read it with: the previous one, if any, no longer works.
  `{:ok, token}`, or `{:error, :forbidden}`.
  """
  def enable_public_link(user, id), do: put_public_token(user, id, new_public_token())

  @doc "Removes the public link of the document of `id`, that `user` may share."
  def disable_public_link(user, id) do
    with {:ok, nil} <- put_public_token(user, id, nil), do: :ok
  end

  defp put_public_token(user, id, token) do
    with {:ok, document_id} <-
           authorized(id, user, :share, fn document ->
             Repo.update_all(from(d in Document, where: d.id == ^document.id),
               set: [public_token: token]
             )

             {:ok, document.id}
           end) do
      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        members_topic(document_id),
        {:public_link_changed, document_id, token}
      )

      {:ok, token}
    end
  end

  # 144 random bits, in the URL's alphabet.
  defp new_public_token,
    do: 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  @doc """
  The document whose public link has `token`, as a viewer reads it:
  `{:ok, document}`, or `{:error, :not_found}`, also when in the trash.
  """
  def get_public_document(token) when is_binary(token) and token != "" do
    case Repo.one(
           from d in Document,
             where: d.public_token == ^token and is_nil(d.deleted_at),
             select: struct(d, @fields)
         ) do
      nil -> {:error, :not_found}
      document -> {:ok, %{document | role: :viewer}}
    end
  end

  def get_public_document(_token), do: {:error, :not_found}

  @doc """
  The token of the public link of the document of `id`, for its DocServer
  (see `Padocs.Document.Access`): `nil` without one, or in the trash.
  """
  def public_token(id) do
    Repo.one(
      from d in Document, where: d.id == ^id and is_nil(d.deleted_at), select: d.public_token
    )
  end

  ## Tags

  @doc """
  The tags of the document of `id`, by label. Whether the user may read it is
  checked beforehand (see `get_document/2`).
  """
  def list_tags(document_id) do
    Repo.all(
      from t in Tag,
        join: l in TagDocument,
        on: l.tag_id == t.id,
        where: l.document_id == ^document_id
    )
    |> Tag.sort_by_label()
  end

  @doc "`documents` with their `tags`, each's by label, in two queries."
  def with_tags([]), do: []

  def with_tags(documents) do
    tags =
      Repo.all(
        from t in Tag,
          join: l in TagDocument,
          on: l.tag_id == t.id,
          where: l.document_id in ^Enum.map(documents, & &1.id),
          select: {l.document_id, t}
      )
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for document <- documents,
        do: %{document | tags: Tag.sort_by_label(Map.get(tags, document.id, []))}
  end

  @doc "The tags `user` can see, by label: those of the documents they can read."
  def visible_tags(user), do: user |> visible_tags_query() |> Repo.all() |> Tag.sort_by_label()

  @doc """
  Among the tags `user` can see, those whose label contains `query`, whatever
  its case; by label, at most 8.
  """
  def search_tags(user, query) do
    user
    |> visible_tags_query()
    |> where([tag: t], fragment("instr(?, ?) > 0", t.key, ^Tag.key(String.trim(query))))
    |> limit(8)
    |> Repo.all()
    |> Tag.sort_by_label()
  end

  @doc """
  The first `limit` tags `user` can see: those they searched the most (see
  `record_tag_search/2`), then those on the most documents they can read, then
  by label.
  """
  def top_tags(user, limit) do
    readable_by(user)
    |> join(:inner, [document: d], l in TagDocument, as: :link, on: l.document_id == d.id)
    |> join(:inner, [link: l], t in Tag, as: :tag, on: t.id == l.tag_id)
    |> join(:left, [tag: t], s in TagSearch,
      as: :search,
      on: s.tag_id == t.id and s.user_id == ^user.id
    )
    |> group_by([tag: t], t.id)
    |> order_by([link: l, tag: t, search: s],
      desc: coalesce(max(s.count), 0),
      desc: count(l.document_id),
      asc: t.key
    )
    |> limit(^limit)
    |> select([tag: t], t)
    |> Repo.all()
  end

  @doc "Counts a search of the documents of `tag_id` by `user`, for `top_tags/2`."
  def record_tag_search(user, tag_id) do
    now = DateTime.utc_now()

    Repo.insert!(%TagSearch{user_id: user.id, tag_id: tag_id, searched_at: now},
      on_conflict: [inc: [count: 1], set: [searched_at: now]],
      conflict_target: [:user_id, :tag_id]
    )

    :ok
  end

  defp visible_tags_query(user) do
    readable_by(user)
    |> join(:inner, [document: d], l in TagDocument, as: :link, on: l.document_id == d.id)
    |> join(:inner, [link: l], t in Tag, as: :tag, on: t.id == l.tag_id)
    |> distinct(true)
    |> order_by([tag: t], t.key)
    |> select([tag: t], t)
  end

  @doc """
  The documents `user` can read that carry the tag of `tag_id`, last updated
  first, with their `role` on each.
  """
  def list_documents_tagged(user, tag_id) do
    readable_by(user)
    |> join(:inner, [document: d], l in TagDocument,
      on: l.document_id == d.id and l.tag_id == ^tag_id
    )
    |> order_by(desc: :updated_at)
    |> with_roles()
  end

  @doc """
  Puts the tag of `label` on a document that `user` can write, creating the tag
  if no document has it yet. `{:document_tags_changed, document_id}` is
  broadcast on `YPersistence.topic/1`.
  """
  def add_tag(document_id, user, label) do
    case Tag.normalize_label(label) do
      nil ->
        {:error, :invalid}

      label ->
        with {:ok, tag} <-
               authorized(document_id, user, :write, fn document ->
                 tag = get_or_create_tag(label)

                 Repo.insert!(%TagDocument{document_id: document.id, tag_id: tag.id},
                   on_conflict: :nothing
                 )

                 {:ok, tag}
               end) do
          broadcast_tags_changed(document_id)
          {:ok, tag}
        end
    end
  end

  # Concurrent creations of the same tag: the first one wins.
  defp get_or_create_tag(label) do
    key = Tag.key(label)

    Repo.insert!(%Tag{label: label, key: key, color: Tag.color_for(label)},
      on_conflict: :nothing,
      conflict_target: :key
    )

    Repo.get_by!(Tag, key: key)
  end

  @doc """
  Takes a tag off a document that `user` can write; the tag is deleted with its
  last document. Broadcast as `add_tag/3`.
  """
  def remove_tag(document_id, user, tag_id) do
    with {:ok, tag_id} <- Ecto.UUID.cast(tag_id),
         {:ok, _} <-
           authorized(document_id, user, :write, fn document ->
             Repo.delete_all(
               from l in TagDocument,
                 where: l.document_id == ^document.id and l.tag_id == ^tag_id
             )

             delete_unused_tags()
             {:ok, tag_id}
           end) do
      broadcast_tags_changed(document_id)
      :ok
    else
      :error -> {:error, :not_found}
      error -> error
    end
  end

  defp delete_unused_tags do
    Repo.delete_all(
      from t in Tag,
        as: :tag,
        where: not exists(from l in TagDocument, where: l.tag_id == parent_as(:tag).id)
    )
  end

  defp broadcast_tags_changed(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      YPersistence.topic(document_id),
      {:document_tags_changed, document_id}
    )
  end
end
