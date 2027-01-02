defmodule Padocs.Document.Tree do
  @moduledoc """
  Document hierarchy operations: listing children and ancestors, creating
  sub-documents, reordering siblings, and moving documents across parents.
  """
  import Ecto.Query

  alias Padocs.Document.{Document, Membership, Policy, Queries, ReceivedLink, ShareLink}
  alias Padocs.SqliteRepo, as: Repo

  @doc """
  The sub-documents of `parents`, documents `user` can read with their `role`
  on each. Each with its `role`, and `has_children`, whether it has
  sub-documents itself.

  Without the accesses' query, whose cost grows with all the documents the
  user can read: a sub-document inherits the accesses of its parent, so its
  role is the best of its parent's, its owner's, its member's and that of a
  link to write received on it.
  """
  def list_children(_user, []), do: []

  def list_children(user, parents) do
    fields = Queries.listed_fields()
    owner_rank = Queries.rank(:owner)
    ranks = Map.new(parents, &{&1.id, Queries.rank(&1.role)})
    linked = linked_query(user)

    from(d in Document,
      as: :document,
      left_join: m in Membership,
      on: m.document_id == d.id and m.user_id == ^user.id,
      where: d.parent_id in ^Map.keys(ranks) and is_nil(d.deleted_at),
      select:
        {struct(d, ^fields), m.role,
         exists(
           from c in Document,
             where: c.parent_id == parent_as(:document).id and is_nil(c.deleted_at),
             select: 1
         ), exists(subquery(linked))}
    )
    |> Repo.all()
    |> Enum.map(fn {document, member_role, has_children, linked} ->
      rank =
        Enum.max([
          ranks[document.parent_id],
          if(document.owner_id == user.id, do: owner_rank, else: 0),
          if(member_role, do: Queries.rank(member_role), else: 0),
          if(linked in [true, 1], do: Queries.rank(:editor), else: 0)
        ])

      %{document | role: Queries.role(rank), has_children: has_children in [true, 1]}
    end)
  end

  @doc """
  The ancestors of `document` that `user` can read, from the root down to its
  parent, with their `role`.
  """
  def list_ancestors(_user, %Document{parent_id: nil}), do: []

  def list_ancestors(user, %Document{parent_id: parent_id}) do
    fields = Queries.listed_fields()
    owner_rank = Queries.rank(:owner)
    linked = linked_query(user)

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
      as: :document,
      on: d.id == c.id,
      left_join: m in Membership,
      on: m.document_id == d.id and m.user_id == ^user.id,
      order_by: [desc: c.depth],
      select: {struct(d, ^fields), m.role, exists(subquery(linked))}
    )
    |> recursive_ctes(true)
    |> with_cte("ancestors", as: ^union_all(first, ^next))
    |> Repo.all()
    |> Enum.flat_map_reduce(0, fn {document, member_role, linked}, parent_rank ->
      rank =
        Enum.max([
          parent_rank,
          if(document.owner_id == user.id, do: owner_rank, else: 0),
          if(member_role, do: Queries.rank(member_role), else: 0),
          if(linked in [true, 1], do: Queries.rank(:editor), else: 0)
        ])

      if rank > 0 and is_nil(document.deleted_at),
        do: {[%{document | role: Queries.role(rank)}], rank},
        else: {[], rank}
    end)
    |> elem(0)
  end

  # Whether `user` received a link to write the document bound as
  # `:document` in the parent query.
  defp linked_query(user) do
    from r in ReceivedLink,
      join: s in ShareLink,
      on: s.id == r.link_id,
      where:
        s.document_id == parent_as(:document).id and s.role == ^:editor and
          r.user_id == ^user.id,
      select: 1
  end

  @doc """
  Creates a sub-document of the document of `parent_id`, which `user` must be
  able to write. `user` owns it; the accesses to the parent apply to it.
  """
  def create_sub_document(user, parent_id) do
    Queries.authorized(user, parent_id, :write, fn parent ->
      # after the other sub-documents
      last =
        Repo.one(from d in Document, where: d.parent_id == ^parent.id, select: max(d.position))

      with {:ok, document} <-
             %Document{
               owner_id: user.id,
               parent_id: parent.id,
               position: (last || -1) + 1
             }
             |> Document.changeset(%{})
             |> Repo.insert() do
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
  def place_document(user, id, sibling_id, place) when place in [:before, :after] do
    result =
      Repo.transact(fn ->
        with {:ok, sibling} <- Queries.get_document(user, sibling_id),
             {:ok, document} <- Queries.get_document(user, id),
             parent_id when not is_nil(parent_id) <- sibling.parent_id,
             false <- sibling.id == document.id do
          if document.parent_id == parent_id do
            reorder_document_in_tx(user, document, parent_id, sibling.id, place)
          else
            move_document_in_tx(user, document, parent_id, {:sibling, sibling.id, place})
          end
        else
          {:error, _} -> {:error, :not_found}
          _ -> {:error, :forbidden}
        end
      end)

    case result do
      {:ok, {:reordered, document, parent_id, ids, user_ids}} ->
        broadcast_children(parent_id, ids, user_ids)
        {:ok, document}

      {:ok, {:moved, document, changes, children, children_user_ids, user_ids}} ->
        broadcast_move(document, changes, children, children_user_ids, user_ids)
        {:ok, document}

      error ->
        error
    end
  end

  @doc """
  Moves the document of `id` under the document of `parent_id`, or to the
  root for `nil`. It then inherits the accesses of its new parent instead of
  the old one's, as do its descendants.

  `user` must be able to share the document and to write the new parent. To
  the root, they must own it: an owner by inheritance would lose it. A
  document cannot go under itself or one of its descendants (`:cycle`).

  The roles changed by the move are broadcast on `members_topic/1`, and
  `{:document_moved, id, parent_id}` on `Queries.user_topic/1` for the
  affected users.

  It goes at `position` among the sub-documents of its new parent, at their
  end for `nil`; `{:children_reordered, parent_id, ids}` is then broadcast
  there too, `ids` those sub-documents in order.
  """
  def move_document(user, id, parent_id, position \\ nil) do
    result =
      Queries.authorized(user, id, :share, fn document ->
        move_document_in_tx(user, document, parent_id, position)
      end)

    with {:ok, {:moved, document, changes, children, children_user_ids, user_ids}} <- result do
      broadcast_move(document, changes, children, children_user_ids, user_ids)
      {:ok, document}
    end
  end

  defp sibling_index(parent_id, document_id, sibling_id, place) do
    others = parent_id |> children_ids() |> List.delete(document_id)

    case Enum.find_index(others, &(&1 == sibling_id)) do
      nil -> {:error, :not_found}
      pos -> {:ok, pos + if(place == :before, do: 0, else: 1), others}
    end
  end

  defp reorder_document_in_tx(user, document, parent_id, sibling_id, place) do
    with {:parent, {:ok, parent}} <- {:parent, Queries.get_document(user, parent_id)},
         true <- Policy.can?(parent.role, :write),
         {:ok, index, others} <- sibling_index(parent_id, document.id, sibling_id, place) do
      ids = put_position(parent_id, document.id, index, others)
      user_ids = Queries.subtree_access_user_ids(parent_id, [parent_id | ids])

      {:ok,
       {:reordered, %{document | position: Enum.find_index(ids, &(&1 == document.id))}, parent_id,
        ids, user_ids}}
    else
      {:parent, _} -> {:error, :forbidden}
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

  # The pages showing them follow the new order (see user_topic/1).
  defp broadcast_children(nil, _ids, _user_ids), do: :ok

  defp broadcast_children(parent_id, ids, user_ids) do
    Queries.broadcast_to_users(user_ids, {:children_reordered, parent_id, ids})
  end

  defp move_document_in_tx(user, document, parent_id, position) do
    if Policy.can?(document.role, :share) do
      with {:ok, parent_id} <- destination(user, document, parent_id),
           {:ok, index, others} <- resolve_position(parent_id, document.id, position) do
        # Only the users whose inherited rank from the parent changes can see
        # their effective role change on the live documents moved.
        old_parent_ranks = parent_ranks(document.parent_id)
        new_parent_ranks = parent_ranks(parent_id)

        affected_users =
          (Map.keys(old_parent_ranks) ++ Map.keys(new_parent_ranks))
          |> Enum.uniq()
          |> Enum.filter(&(Map.get(old_parent_ranks, &1, 0) != Map.get(new_parent_ranks, &1, 0)))

        changes =
          move_role_changes(
            document.id,
            affected_users,
            old_parent_ranks,
            new_parent_ranks
          )

        Repo.update_all(from(d in Document, where: d.id == ^document.id),
          set: [parent_id: parent_id]
        )

        children = put_position(parent_id, document.id, index, others)

        children_user_ids =
          if parent_id do
            Enum.uniq(Map.keys(new_parent_ranks) ++ Queries.direct_access_user_ids(children))
          else
            []
          end

        user_ids =
          Map.keys(old_parent_ranks) ++
            Map.keys(new_parent_ranks) ++
            Queries.direct_access_user_ids(Queries.subtree_ids(document.id))

        position = Enum.find_index(children, &(&1 == document.id))

        {:ok,
         {:moved, %{document | parent_id: parent_id, position: position}, changes, children,
          children_user_ids, Enum.uniq(user_ids)}}
      end
    else
      {:error, :forbidden}
    end
  end

  defp resolve_position(parent_id, document_id, {:sibling, sibling_id, place}),
    do: sibling_index(parent_id, document_id, sibling_id, place)

  defp resolve_position(_parent_id, _document_id, position), do: {:ok, position, nil}

  defp broadcast_move(document, changes, children, children_user_ids, user_ids) do
    for {id, user_id, role} <- changes, do: Queries.broadcast_role(id, user_id, role)
    broadcast_children(document.parent_id, children, children_user_ids)
    Queries.broadcast_to_users(user_ids, {:document_moved, document.id, document.parent_id})
  end

  defp destination(%{id: owner_id}, %Document{owner_id: owner_id}, nil), do: {:ok, nil}
  defp destination(_user, _document, nil), do: {:error, :forbidden}

  defp destination(user, %Document{id: id}, parent_id) do
    with {:ok, parent_id} <- Ecto.UUID.cast(parent_id),
         false <- ancestor_of?(id, parent_id),
         {:ok, parent} <- Queries.get_document(user, parent_id),
         true <- Policy.can?(parent.role, :write) do
      {:ok, parent_id}
    else
      true -> {:error, :cycle}
      _ -> {:error, :forbidden}
    end
  end

  defp ancestor_of?(id, id), do: true

  defp ancestor_of?(document_id, target_id) do
    first =
      from d in Document,
        where: d.id == ^target_id,
        select: %{id: d.id, parent_id: d.parent_id}

    next =
      from d in Document,
        join: a in "ancestors",
        on: d.id == a.parent_id,
        select: %{id: d.id, parent_id: d.parent_id}

    from(a in "ancestors", where: a.id == ^document_id)
    |> recursive_ctes(true)
    |> with_cte("ancestors", as: ^union_all(first, ^next))
    |> Repo.exists?()
  end

  # The numeric rank of each user with a role on the document of `id`,
  # inherited or not.
  defp parent_ranks(nil), do: %{}

  defp parent_ranks(id) do
    case Queries.access_rights(id) do
      {:ok, roles} -> Map.new(roles, fn {user_id, role} -> {user_id, Queries.rank(role)} end)
      :error -> %{}
    end
  end

  # Computes `{document_id, user_id, new_role}` for every live document in the
  # moved subtree whose effective role changes for an affected user, joining
  # memberships directly against the subtree CTE so only `affected_users` is
  # chunked (avoiding a doc-chunks × user-chunks query product under the write
  # lock).
  defp move_role_changes(_root_id, [], _old_ranks, _new_ranks), do: []

  defp move_role_changes(root_id, affected_users, old_parent_ranks, new_parent_ranks) do
    live_subtree = live_subtree_cte(root_id)

    live_nodes =
      from(d in Document,
        join: s in "live_subtree",
        on: d.id == s.id,
        select: {d.id, d.parent_id, d.owner_id}
      )
      |> recursive_ctes(true)
      |> with_cte("live_subtree", as: ^live_subtree)
      |> Repo.all()

    memberships =
      for user_chunk <- Enum.chunk_every(affected_users, 500),
          {key, role} <-
            from(m in Membership,
              join: s in "live_subtree",
              on: m.document_id == s.id,
              where: m.user_id in ^user_chunk,
              select: {{m.document_id, m.user_id}, m.role}
            )
            |> recursive_ctes(true)
            |> with_cte("live_subtree", as: ^live_subtree)
            |> Repo.all(),
          into: %{} do
        {key, Queries.rank(role)}
      end

    # The links to write received in the subtree give their editors the same
    # as a membership would
    editor_rank = Queries.rank(:editor)

    memberships =
      for user_chunk <- Enum.chunk_every(affected_users, 500),
          key <-
            from(r in ReceivedLink,
              join: s in ShareLink,
              on: s.id == r.link_id and s.role == ^:editor,
              join: ls in "live_subtree",
              on: s.document_id == ls.id,
              where: r.user_id in ^user_chunk,
              select: {s.document_id, r.user_id}
            )
            |> recursive_ctes(true)
            |> with_cte("live_subtree", as: ^live_subtree)
            |> Repo.all(),
          reduce: memberships do
        memberships -> Map.update(memberships, key, editor_rank, &max(&1, editor_rank))
      end

    nodes_by_id = Map.new(live_nodes, fn {id, _p, owner_id} -> {id, owner_id} end)

    children_by_parent =
      Enum.group_by(live_nodes, &elem(&1, 1), &elem(&1, 0))

    owner_rank = Queries.rank(:owner)

    for user_id <- affected_users,
        old_in = Map.get(old_parent_ranks, user_id, 0),
        new_in = Map.get(new_parent_ranks, user_id, 0),
        change <-
          walk_role_changes(
            root_id,
            user_id,
            old_in,
            new_in,
            nodes_by_id,
            children_by_parent,
            memberships,
            owner_rank,
            []
          ) do
      change
    end
  end

  defp walk_role_changes(
         id,
         user_id,
         parent_before,
         parent_after,
         nodes_by_id,
         children_by_parent,
         memberships,
         owner_rank,
         acc
       ) do
    case Map.fetch(nodes_by_id, id) do
      :error ->
        acc

      {:ok, owner_id} ->
        direct =
          max(
            if(owner_id == user_id, do: owner_rank, else: 0),
            Map.get(memberships, {id, user_id}, 0)
          )

        before_rank = max(parent_before, direct)
        after_rank = max(parent_after, direct)

        acc =
          if after_rank != before_rank do
            [{id, user_id, Queries.role(after_rank)} | acc]
          else
            acc
          end

        if before_rank == after_rank do
          # Both branches converged (e.g. a direct owner/member inside the
          # subtree dominates both old and new parent ranks): no descendant
          # can differ either.
          acc
        else
          Enum.reduce(Map.get(children_by_parent, id, []), acc, fn child_id, acc ->
            walk_role_changes(
              child_id,
              user_id,
              before_rank,
              after_rank,
              nodes_by_id,
              children_by_parent,
              memberships,
              owner_rank,
              acc
            )
          end)
        end
    end
  end

  @doc """
  `query` (whose document is bound as `:document`) narrowed to the tree under
  `root_id`, itself included, out of the trash.
  """
  def in_subtree(query, root_id) do
    query
    |> join(:inner, [document: d], s in "live_subtree", on: s.id == d.id)
    |> recursive_ctes(true)
    |> with_cte("live_subtree", as: ^live_subtree_cte(root_id))
  end

  @doc """
  The documents of the tree under `root_id`, itself included, that `user` can
  read, in the order of the tree: `{document, depth}`, each parent before its
  sub-documents, those by position. A document whose parent `user` cannot
  read comes after the root's, at depth 0.
  """
  def list_subtree_documents(user, root_id) do
    documents =
      from(d in Document, as: :document)
      |> in_subtree(root_id)
      |> Queries.readable(user)
      |> Queries.role_up(user)
      |> Repo.all()
      |> Enum.map(fn {document, rank} -> %{document | role: Queries.role(rank)} end)

    ids = MapSet.new(documents, & &1.id)
    {tops, below} = Enum.split_with(documents, &(not MapSet.member?(ids, &1.parent_id)))
    children = below |> Enum.group_by(& &1.parent_id) |> Map.new(fn {k, v} -> {k, sorted(v)} end)

    tops
    |> sorted()
    |> Enum.sort_by(&(&1.id != root_id))
    |> Enum.flat_map(&walk(&1, 0, children))
  end

  defp walk(document, depth, children) do
    [
      {document, depth}
      | Enum.flat_map(Map.get(children, document.id, []), &walk(&1, depth + 1, children))
    ]
  end

  # As in the tree panel: by position, then by creation.
  defp sorted(documents),
    do:
      Enum.sort_by(
        documents,
        &{&1.position || 2_147_483_647, DateTime.to_unix(&1.inserted_at, :microsecond)}
      )

  defp live_subtree_cte(root_id) do
    first =
      from d in Document,
        where: d.id == ^root_id and is_nil(d.deleted_at),
        select: %{id: d.id}

    next =
      from d in Document,
        join: s in "live_subtree",
        on: d.parent_id == s.id,
        where: is_nil(d.deleted_at),
        select: %{id: d.id}

    union_all(first, ^next)
  end
end
