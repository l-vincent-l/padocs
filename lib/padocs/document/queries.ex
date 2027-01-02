defmodule Padocs.Document.Queries do
  @moduledoc """
  Shared access queries, ancestor walks, role ranks, authorization wrappers,
  and access PubSub broadcasts for `Padocs.Document`.
  """
  import Ecto.Query
  import Padocs.Document.AccessSQL

  alias Padocs.Accounts.User
  alias Padocs.Document.{Document, Membership, Policy, ReceivedLink, ShareLink}
  alias Padocs.SqliteRepo, as: Repo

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

  @doc "The fields of a document read to list it: not its content."
  def listed_fields, do: @fields

  @doc "The numeric rank for a role (`:owner`, `:editor`, `:viewer`)."
  def rank(role), do: Map.fetch!(@ranks, role)

  @doc "The role atom for a numeric rank, or `nil`."
  def role(rank), do: Enum.find_value(@ranks, fn {role, r} -> r == rank && role end)

  @doc """
  The documents `user` can read, each with `user`'s best `rank` on it, as
  `:access`. Not those in the trash: a document goes there with its
  sub-documents, so none inherits an access from one there.
  """
  def readable_by(user) do
    from d in Document,
      as: :document,
      join: a in subquery(ranks(user)),
      as: :access,
      on: a.id == d.id,
      where: is_nil(d.deleted_at)
  end

  @doc """
  The documents `user` can access: those they own, are a member of, or
  received a link to write (see `Padocs.Document.ShareLink`), and their
  descendants, which inherit the access. `%{id, rank}`, the best rank for
  each.
  """
  def ranks(user) do
    owned = from d in Document, where: d.owner_id == ^user.id, select: %{id: d.id, rank: 3}

    shared =
      from m in Membership,
        where: m.user_id == ^user.id,
        select: %{
          id: m.document_id,
          rank: fragment("CASE ? WHEN 'editor' THEN 2 ELSE 1 END", m.role)
        }

    linked =
      from r in ReceivedLink,
        join: s in ShareLink,
        on: s.id == r.link_id,
        where: r.user_id == ^user.id and s.role == ^:editor,
        select: %{id: s.document_id, rank: 2}

    inherited =
      from d in Document,
        join: a in "accesses",
        on: d.parent_id == a.id,
        select: %{id: d.id, rank: a.rank}

    from(a in "accesses", group_by: a.id, select: %{id: a.id, rank: max(a.rank)})
    |> recursive_ctes(true)
    |> with_cte("accesses",
      as: ^(owned |> union(^shared) |> union(^linked) |> union(^inherited))
    )
  end

  @doc "Executes `query` (bound as `:document` and `:access`) and attaches `:role`."
  def with_roles(query) do
    query
    |> select([document: d, access: a], {struct(d, @fields), a.rank})
    |> Repo.all()
    |> Enum.map(fn {document, rank} -> %{document | role: role(rank)} end)
  end

  @doc """
  Keeps, of `query`, the documents bound as `:document` that `user` can
  read: not in the trash, and owned by them, shared with them or reached
  through a link to write they received, or one of their ancestors. Each
  one's ancestors are walked up (see `Padocs.Document.AccessSQL`), rather
  than all the accesses of `user` listed as `readable_by/1` does: for
  queries stopping at a few documents, e.g. the best matches of a search.
  """
  def readable(query, user) do
    where(
      query,
      [document: d],
      is_nil(d.deleted_at) and readable_up(d.id, d.parent_id, d.owner_id, ^user.id)
    )
  end

  @doc """
  Selects `{document, rank}` for the document bound as `:document`, walking up
  its ancestors rather than listing all documents `user` can read. `rank` is
  `nil` without access.
  """
  def role_up(query, user, fields \\ @fields) do
    select(
      query,
      [document: d],
      {struct(d, ^fields), rank_up(d.id, d.parent_id, d.owner_id, ^user.id)}
    )
  end

  @doc """
  The document of `id`, if `user` can read it, with their `role` on it:
  `{:ok, document}` or `{:error, :not_found}`.
  """
  def get_document(user, id, fields \\ @fields) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {document, rank} when is_integer(rank) <-
           from(d in Document, as: :document, where: d.id == ^id and is_nil(d.deleted_at))
           |> role_up(user, fields)
           |> Repo.one() do
      {:ok, %{document | role: role(rank)}}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "The ids of the document of `id` and of its descendants."
  def subtree_ids(id) do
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

      linked = for user_id <- chain_link_editors(id), do: {user_id, @ranks.editor}

      roles =
        (owners ++ members ++ linked)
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
    from(c in "chain",
      join: d in Document,
      on: d.id == c.id,
      left_join: m in Membership,
      on: m.document_id == d.id,
      select: {d.owner_id, m.user_id, m.role}
    )
    |> with_chain(id)
    |> Repo.all()
  end

  # The users who received a link to write the document of `id` or one of
  # its ancestors: a query of its own over the same chain, rather than a
  # product of the members and the receptions.
  defp chain_link_editors(id) do
    from(c in "chain",
      join: s in ShareLink,
      on: s.document_id == c.id and s.role == ^:editor,
      join: r in ReceivedLink,
      on: r.link_id == s.id,
      distinct: true,
      select: r.user_id
    )
    |> with_chain(id)
    |> Repo.all()
  end

  @doc """
  The ids of the strict ancestors of the document of `id`, the nearest first;
  empty when `id` has no parent or is in the trash.
  """
  def ancestor_ids(id) do
    for {ancestor_id, depth} <- chain_ids(id), depth > 0, do: ancestor_id
  end

  @doc """
  The ids of the document of `id` and of its ancestors, the nearest first
  (`{id, depth}`, 0 for the document); none for a document in the trash.
  """
  def chain_ids(id) do
    from(c in "chain", order_by: c.depth, select: {c.id, c.depth})
    |> with_chain(id)
    |> Repo.all()
  end

  @doc """
  `query`, over the CTE "chain": the document of `id`, out of the trash, and
  its ancestors, each `%{id, parent_id, depth}`, `depth` 0 for the document.
  """
  def with_chain(query, id) do
    first =
      from d in Document,
        where: d.id == ^id and is_nil(d.deleted_at),
        select: %{id: d.id, parent_id: d.parent_id, depth: 0}

    next =
      from d in Document,
        join: c in "chain",
        on: d.id == c.parent_id,
        select: %{id: d.id, parent_id: d.parent_id, depth: c.depth + 1}

    query
    |> recursive_ctes(true)
    |> with_cte("chain", as: ^union_all(first, ^next))
  end

  @doc """
  PubSub topic for public document viewers (`PublicDocumentLive`) to receive
  direct deletion notifications (`{:document_deleted, document_id}`) without
  requiring a database round trip.
  """
  def public_topic(document_id), do: "document_public:#{document_id}"

  @doc "Broadcasts `{:document_deleted, document_id}` on `public_topic/1`."
  def broadcast_public_deleted(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      public_topic(document_id),
      {:document_deleted, document_id}
    )
  end

  @doc """
  PubSub topic for document lifecycle events relevant to a specific user:
  `{:document_deleted, document_id}`, `{:document_moved, document_id, parent_id}`,
  and `{:children_reordered, parent_id, ids}`.
  """
  def user_topic(user_id), do: "user_documents:#{user_id}"

  @doc "Broadcasts `message` on `user_topic/1` for each unique user id."
  def broadcast_to_users(user_ids, message) do
    for user_id <- Enum.uniq(user_ids) do
      Phoenix.PubSub.broadcast(Padocs.PubSub, user_topic(user_id), message)
    end

    :ok
  end

  @doc "The ids of the users with access to `document_id` (via it or its ancestors)."
  def access_user_ids(document_id) do
    case access_rights(document_id) do
      {:ok, roles} -> Map.keys(roles)
      :error -> []
    end
  end

  @doc """
  The ids of the users with direct ownership, membership or a link to write
  received on any document in `document_ids`.
  """
  def direct_access_user_ids([]), do: []

  def direct_access_user_ids(document_ids) do
    owners =
      Repo.all(
        from d in Document,
          where: d.id in ^document_ids,
          select: d.owner_id
      )

    members =
      Repo.all(
        from m in Membership,
          where: m.document_id in ^document_ids,
          select: m.user_id
      )

    linked =
      Repo.all(
        from r in ReceivedLink,
          join: s in ShareLink,
          on: s.id == r.link_id,
          where: s.document_id in ^document_ids and s.role == ^:editor,
          select: r.user_id
      )

    Enum.uniq(owners ++ members ++ linked)
  end

  @doc """
  The ids of all users who have access to `root_id` (via its ancestors) or
  directly to any document in `document_ids`.
  """
  def subtree_access_user_ids(root_id, document_ids) do
    Enum.uniq(access_user_ids(root_id) ++ direct_access_user_ids(document_ids))
  end

  @doc """
  PubSub topic on which `{:member_changed, document_id, user_id, role}` is
  broadcast when the role of a user on a document changed: a member added,
  changed or removed, on it or one of its ancestors. `role` is the user's
  role on it now, `nil` without access.

  `{:access_reloaded, document_id}` is broadcast there when all the roles may
  have changed: the document put in the trash, where it has none, or
  restored; a link to write given, renewed, removed, accepted or left, on it
  or an ancestor; its link to read given, renewed or removed. They are read
  again with `access_rights/1` and `Padocs.Document.read_link_token/1`.

  `{:share_links_changed, document_id}` is broadcast there when a link of
  the document changed, or the editors of its link to write, for the pages
  showing them (see `PadocsWeb.DocumentLive`).
  """
  def members_topic(document_id), do: "document_members:#{document_id}"

  def broadcast_access_reloaded(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      members_topic(document_id),
      {:access_reloaded, document_id}
    )
  end

  @doc """
  Broadcasts `{:access_reloaded, id}` for each document id in `ids`.
  Use when the subtree ids were captured inside the revoking transaction.
  """
  def broadcast_access_reloaded_ids(ids) do
    for id <- ids, do: broadcast_access_reloaded(id)
    :ok
  end

  @doc """
  Broadcasts `{:access_reloaded, id}` for the document of `document_id` and
  each of its descendants out of the trash, which inherit its roles.
  """
  def broadcast_subtree_access_reloaded(document_id) do
    document_id |> live_subtree_ids() |> broadcast_access_reloaded_ids()
  end

  @doc "Broadcasts `{:share_links_changed, document_id}` on `members_topic/1`."
  def broadcast_share_links_changed(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      members_topic(document_id),
      {:share_links_changed, document_id}
    )
  end

  @doc """
  The ids of the document of `document_id` and its descendants, out of the
  trash (where none keeps a role), in one filtered recursive CTE.
  """
  def live_subtree_ids(document_id) do
    first =
      from d in Document,
        where: d.id == ^document_id and is_nil(d.deleted_at),
        select: %{id: d.id}

    next =
      from d in Document,
        join: s in "live_subtree",
        on: d.parent_id == s.id,
        where: is_nil(d.deleted_at),
        select: %{id: d.id}

    from(s in "live_subtree", select: s.id)
    |> recursive_ctes(true)
    |> with_cte("live_subtree", as: ^union_all(first, ^next))
    |> Repo.all()
  end

  # Broadcast for the document of `document_id` and its descendants, which
  # inherit the change; not those in the trash, which keep no role (ranks/1
  # ignores the trash).
  def broadcast_member_changed(document_id, user_id) do
    case live_subtree_ids(document_id) do
      [] ->
        :ok

      ids ->
        ranks = user_ranks(user_id, ids)
        for id <- ids, do: broadcast_role(id, user_id, role(ranks[id]))
        :ok
    end
  end

  def broadcast_role(document_id, user_id, role) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      members_topic(document_id),
      {:member_changed, document_id, user_id, role}
    )
  end

  @doc "The best rank of the user of `user_id` on each of the documents of `ids` they can access."
  def user_ranks(_user_id, []), do: %{}

  def user_ranks(user_id, ids) do
    Repo.all(
      from a in subquery(ranks(%User{id: user_id})),
        where: a.id in ^ids,
        select: {a.id, a.rank}
    )
    |> Map.new()
  end

  @doc """
  Runs `fun` if `user` may do `action` on the document of `id`, in the same
  write transaction as the reading of their role.
  """
  def authorized(user, id, action, fun) do
    Repo.transact(fn -> check_authorized(user, id, action, fun) end)
  end

  @doc """
  Same in a deferred read-only transaction: SQLite and libSQL give a
  consistent snapshot across the role check and `fun`'s reads without
  acquiring SQLite's write lock.
  """
  def authorized_read(user, id, action, fun) do
    Repo.transact(fn -> check_authorized(user, id, action, fun) end, mode: :deferred)
  end

  defp check_authorized(user, id, action, fun) do
    case get_document(user, id) do
      {:ok, document} ->
        if Policy.can?(document.role, action), do: fun.(document), else: {:error, :forbidden}

      {:error, _} ->
        {:error, :forbidden}
    end
  end
end
