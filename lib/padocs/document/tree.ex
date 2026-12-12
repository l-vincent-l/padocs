defmodule Padocs.Document.Tree do
  @moduledoc """
  Document hierarchy operations: listing children and ancestors, creating
  sub-documents, reordering siblings, and moving documents across parents.
  """
  import Ecto.Query

  alias Padocs.Document.{Document, Membership, Policy, Queries, YPersistence}
  alias Padocs.SqliteRepo, as: Repo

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
    fields = Queries.listed_fields()
    owner_rank = Queries.rank(:owner)
    ranks = Map.new(parents, &{&1.id, Queries.rank(&1.role)})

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
         )}
    )
    |> Repo.all()
    |> Enum.map(fn {document, member_role, has_children} ->
      rank =
        Enum.max([
          ranks[document.parent_id],
          if(document.owner_id == user.id, do: owner_rank, else: 0),
          if(member_role, do: Queries.rank(member_role), else: 0)
        ])

      %{document | role: Queries.role(rank), has_children: has_children in [true, 1]}
    end)
  end

  @doc """
  The ancestors of `document` that `user` can read, from the root down to its
  parent, with their `role`.
  """
  def list_ancestors(%Document{parent_id: nil}, _user), do: []

  def list_ancestors(%Document{parent_id: parent_id}, user) do
    fields = Queries.listed_fields()
    owner_rank = Queries.rank(:owner)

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
      select: {struct(d, ^fields), m.role}
    )
    |> recursive_ctes(true)
    |> with_cte("ancestors", as: ^union_all(first, ^next))
    |> Repo.all()
    |> Enum.flat_map_reduce(0, fn {document, member_role}, parent_rank ->
      rank =
        Enum.max([
          parent_rank,
          if(document.owner_id == user.id, do: owner_rank, else: 0),
          if(member_role, do: Queries.rank(member_role), else: 0)
        ])

      if rank > 0 and is_nil(document.deleted_at),
        do: {[%{document | role: Queries.role(rank)}], rank},
        else: {[], rank}
    end)
    |> elem(0)
  end

  @doc """
  Creates a sub-document of the document of `parent_id`, which `user` must be
  able to write. `user` owns it; the accesses to the parent apply to it.
  """
  def create_sub_document(parent_id, user) do
    Queries.authorized(parent_id, user, :write, fn parent ->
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
        with {:ok, sibling} <- Queries.get_document(sibling_id, user),
             {:ok, document} <- Queries.get_document(id, user),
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
      Queries.authorized(id, user, :share, fn document ->
        move_document_in_tx(document, parent_id, user, position)
      end)

    with {:ok, {:moved, document, changes, children}} <- result do
      broadcast_move(document, changes, children)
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

  defp reorder_document_in_tx(document, parent_id, sibling_id, place, user) do
    with {:parent, {:ok, parent}} <- {:parent, Queries.get_document(parent_id, user)},
         true <- Policy.can?(parent.role, :write),
         {:ok, index, others} <- sibling_index(parent_id, document.id, sibling_id, place) do
      ids = put_position(parent_id, document.id, index, others)

      {:ok,
       {:reordered, %{document | position: Enum.find_index(ids, &(&1 == document.id))}, parent_id,
        ids}}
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

  # The pages showing them follow the new order (see documents_topic/0).
  defp broadcast_children(nil, _ids), do: :ok

  defp broadcast_children(parent_id, ids) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      YPersistence.documents_topic(),
      {:children_reordered, parent_id, ids}
    )
  end

  defp move_document_in_tx(document, parent_id, user, position) do
    if Policy.can?(document.role, :share) do
      ids = Queries.subtree_ids(document.id)

      with {:ok, parent_id} <- destination(document, parent_id, ids, user),
           {:ok, index, others} <- resolve_position(parent_id, document.id, position) do
        # Only the users with a role on the old or new parent can see theirs
        # change, on the live documents moved.
        live_ids =
          Repo.all(from d in Document, where: d.id in ^ids and is_nil(d.deleted_at), select: d.id)

        users = Enum.uniq(parent_users(document.parent_id) ++ parent_users(parent_id))
        before = Map.new(users, &{&1, Queries.user_ranks(&1, live_ids)})

        Repo.update_all(from(d in Document, where: d.id == ^document.id),
          set: [parent_id: parent_id]
        )

        children = put_position(parent_id, document.id, index, others)

        changes =
          for user_id <- users,
              now = Queries.user_ranks(user_id, live_ids),
              id <- live_ids,
              now[id] != before[user_id][id],
              do: {id, user_id, Queries.role(now[id])}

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
    for {id, user_id, role} <- changes, do: Queries.broadcast_role(id, user_id, role)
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
         {:ok, parent} <- Queries.get_document(parent_id, user),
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
    case Queries.access_rights(id) do
      {:ok, roles} -> Map.keys(roles)
      :error -> []
    end
  end
end
