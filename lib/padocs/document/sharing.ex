defmodule Padocs.Document.Sharing do
  @moduledoc """
  Document members, inherited access listings, and the links sharing a
  document (see ADR 0014 and `Padocs.Document.ShareLink`): the link to read,
  public, and the link to write, whose receptions
  (`Padocs.Document.ReceivedLink`) are a source of the editor role besides
  the owner and the members.

  A change of the links or of their receptions is broadcast on
  `Padocs.Document.members_topic/1`, after its transaction:
  `{:access_reloaded, id}` for the documents whose roles it changes (those
  of the subtree for a link to write), read again by their DocServers, and
  `{:share_links_changed, id}` for the pages showing the links.
  """
  import Ecto.Query
  import Padocs.Document.AccessSQL
  # The messages of the changesets, translated where shown (see
  # PadocsWeb.CoreComponents.translate_error/1)
  use Gettext, backend: Padocs.Gettext

  alias Ecto.Changeset
  alias Padocs.Accounts
  alias Padocs.Accounts.User

  alias Padocs.Document.{
    Document,
    Membership,
    Policy,
    Queries,
    ReceivedLink,
    ShareLink,
    Tree
  }

  alias Padocs.SqliteRepo, as: Repo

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
           Queries.authorized(owner, document_id, :share, fn document ->
             with {:ok, user} <- member_user(changeset, email, owner, document) do
               %Membership{document_id: document.id, user_id: user.id, role: role}
               |> Repo.insert!(
                 on_conflict: [set: [role: role]],
                 conflict_target: [:document_id, :user_id]
               )

               {:ok, member_by_user(document.id, user.id)}
             end
           end) do
      Queries.broadcast_member_changed(document_id, member.user_id)
      {:ok, member}
    end
  end

  @doc """
  The members of a document that `owner` owns: `%{id, user_id, email, role}`;
  none for another user.
  """
  def list_members(owner, document_id) do
    case Queries.authorized_read(owner, document_id, :share, &{:ok, members(&1.id)}) do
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
    case Queries.authorized_read(
           user,
           document_id,
           :share,
           &{:ok, inherited_accesses(&1, user)}
         ) do
      {:ok, accesses} -> accesses
      {:error, _} -> []
    end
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
               {:ok, document} <- Queries.get_document(owner, membership.document_id),
               true <- Policy.can?(document.role, :share) do
            {1, _} =
              Repo.update_all(from(m in Membership, where: m.id == ^membership.id),
                set: [role: role]
              )

            {:ok, {membership, member_by_id(membership.id)}}
          else
            _ -> {:error, :not_found}
          end
        end)
      else
        _ -> {:error, :not_found}
      end

    with {:ok, {membership, member}} <- result do
      Queries.broadcast_member_changed(membership.document_id, membership.user_id)
      {:ok, member}
    end
  end

  @doc "Removes a member of a document that `owner` owns."
  def remove_member(owner, membership_id) do
    result =
      with {:ok, membership_id} <- Ecto.UUID.cast(membership_id) do
        Repo.transact(fn ->
          with %Membership{} = membership <- Repo.get(Membership, membership_id),
               {:ok, document} <- Queries.get_document(owner, membership.document_id),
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
      Queries.broadcast_member_changed(membership.document_id, membership.user_id)
      :ok
    end
  end

  ## Links (see ADR 0014)

  @doc """
  The links of the document of `document_id`, which `user` may share:
  `{:ok, %{viewer: link, editor: link}}`, each a `ShareLink` or `nil`, or
  `{:error, :forbidden}`.
  """
  def share_links(user, document_id) do
    Queries.authorized_read(user, document_id, :share, fn document ->
      links = Repo.all(from s in ShareLink, where: s.document_id == ^document.id)

      {:ok,
       %{
         viewer: Enum.find(links, &(&1.role == :viewer)),
         editor: Enum.find(links, &(&1.role == :editor))
       }}
    end)
  end

  @doc """
  The link to write the document of `document_id` inherits from its nearest
  ancestor having one, for `user` who may share it: `nil` without, else
  `%{from: %{id, title}, editors_count: count}`, `from` `nil` for an
  ancestor `user` cannot read, whose title they must not see.
  """
  def inherited_write_link(user, document_id) do
    result =
      Queries.authorized_read(user, document_id, :share, fn document ->
        {:ok, nearest_ancestor_write_link(user, document)}
      end)

    case result do
      {:ok, link} -> link
      {:error, _} -> nil
    end
  end

  @doc """
  Gives the document of `document_id`, which `user` may share, a new link of
  `role`, `:viewer` (to read) or `:editor` (to write): the previous one, if
  any, stops working, and those who received it lose what it gave (see
  `Padocs.Document.Access`). `{:ok, link}` or `{:error, :forbidden}`.
  """
  def enable_link(user, document_id, role) when role in [:viewer, :editor] do
    result =
      Queries.authorized(user, document_id, :share, fn document ->
        deleted_receptions = delete_link(document.id, role)

        subtree_ids =
          if role == :editor and deleted_receptions > 0,
            do: Queries.live_subtree_ids(document.id),
            else: []

        link =
          Repo.insert!(%ShareLink{
            document_id: document.id,
            role: role,
            token: new_token(),
            created_by_id: user.id
          })

        {:ok, {link, subtree_ids}}
      end)

    with {:ok, {link, subtree_ids}} <- result do
      broadcast_link_changed(link.document_id, role, subtree_ids)
      {:ok, link}
    end
  end

  def enable_link(_user, _document_id, _role), do: {:error, :forbidden}

  @doc """
  Removes the link of `role` of the document of `document_id`, which `user`
  may share, and its receptions: `:ok` or `{:error, :forbidden}`.
  """
  def disable_link(user, document_id, role) when role in [:viewer, :editor] do
    result =
      Queries.authorized(user, document_id, :share, fn document ->
        deleted_receptions = delete_link(document.id, role)

        subtree_ids =
          if role == :editor and deleted_receptions > 0,
            do: Queries.live_subtree_ids(document.id),
            else: []

        {:ok, {document.id, subtree_ids}}
      end)

    with {:ok, {id, subtree_ids}} <- result do
      broadcast_link_changed(id, role, subtree_ids)
      :ok
    end
  end

  def disable_link(_user, _document_id, _role), do: {:error, :forbidden}

  @doc """
  The editors through the link to write of the document of `document_id`,
  which `user` may share, the last arrived first, at most `limit`, and how
  many they are: `{editors, count}`, each `%{id, user_id, email, confirmed?,
  inserted_at}`. Excludes users who would keep edit access if this link were
  renewed (owners, explicit `:editor` members in the ancestor chain, or users
  holding a received `:editor` link on a strict ancestor); `{[], 0}` for a
  user who may not share it.
  """
  def list_link_editors(user, document_id, limit \\ 10) do
    result =
      Queries.authorized_read(user, document_id, :share, fn document ->
        query = effective_link_editors_query(document.id)

        editors =
          Repo.all(
            from [r, _s, u] in query,
              order_by: [desc: r.inserted_at, asc: u.email],
              limit: ^limit,
              select: %{
                id: r.id,
                user_id: u.id,
                email: u.email,
                confirmed_at: u.confirmed_at,
                inserted_at: r.inserted_at
              }
          )

        editors = Enum.map(editors, &Map.put(&1, :confirmed?, &1.confirmed_at != nil))
        {:ok, {editors, Repo.aggregate(query, :count)}}
      end)

    case result do
      {:ok, editors} -> editors
      {:error, _} -> {[], 0}
    end
  end

  @doc """
  The link of `role` whose token is `token`, and its document out of the
  trash: `{:ok, link, document}` or `{:error, :not_found}`. A token of the
  other role does not match.
  """
  def get_link(token, role)
      when is_binary(token) and token != "" and role in [:viewer, :editor] do
    fields = Queries.listed_fields()

    case Repo.one(
           from s in ShareLink,
             join: d in Document,
             on: d.id == s.document_id,
             where: s.token == ^token and s.role == ^role and is_nil(d.deleted_at),
             select: {s, struct(d, ^fields)}
         ) do
      nil -> {:error, :not_found}
      {link, document} -> {:ok, link, document}
    end
  end

  def get_link(_token, _role), do: {:error, :not_found}

  @doc """
  The document whose link to read has `token`, as a viewer reads it:
  `{:ok, document}`, or `{:error, :not_found}`, also when in the trash, or
  for the token of a link to write.
  """
  def get_public_document(token) do
    with {:ok, _link, document} <- get_link(token, :viewer) do
      {:ok, %{document | role: :viewer}}
    end
  end

  @doc """
  The token of the link to read of the document of `document_id`, for its
  DocServer (see `Padocs.Document.Access`) and its files: `nil` without one,
  or in the trash.
  """
  def read_link_token(document_id) do
    case Ecto.UUID.cast(document_id) do
      {:ok, id} ->
        Repo.one(
          from s in ShareLink,
            join: d in Document,
            on: d.id == s.document_id,
            where: s.document_id == ^id and s.role == ^:viewer and is_nil(d.deleted_at),
            select: s.token
        )

      :error ->
        nil
    end
  end

  @doc """
  What the link to write of `token` would give `user`, without changing
  anything: `{:ok, document, status}`, `status` `:sign_in` when `user` is
  `nil`, `:owner` or `:editor` when they already own or edit the document,
  `:join` otherwise; or `{:error, :not_found}`.
  """
  def write_link_status(nil, token) do
    with {:ok, _link, document} <- get_link(token, :editor) do
      {:ok, document, :sign_in}
    end
  end

  def write_link_status(user, token) do
    with {:ok, _link, document} <- get_link(token, :editor) do
      {:ok, document, status(user, document)}
    end
  end

  @doc """
  `user` accepts the link to write of `token`: they become an editor of its
  document and of its sub-documents, unless they already own or edit it.
  `{:ok, document, :received | :owner | :editor}`, or `{:error, :not_found}`.
  """
  def receive_write_link(user, token) do
    result =
      Repo.transact(fn ->
        with {:ok, link, document} <- get_link(token, :editor) do
          case status(user, document) do
            :join ->
              insert_reception(user, link)
              subtree_ids = Queries.live_subtree_ids(document.id)
              {:ok, {%{document | role: :editor}, :received, subtree_ids}}

            status ->
              {:ok, {%{document | role: status}, status, []}}
          end
        end
      end)

    case result do
      {:ok, {document, :received, subtree_ids}} ->
        Queries.broadcast_access_reloaded_ids(subtree_ids)
        Queries.broadcast_share_links_changed(document.id)
        {:ok, document, :received}

      {:ok, {document, status, _subtree_ids}} ->
        {:ok, document, status}

      error ->
        error
    end
  end

  @doc """
  Saves the link to read of `token` among the documents shared with `user`
  (see `Padocs.Document.list_shared_documents/2`), giving no role:
  `{:ok, document}` or `{:error, :not_found}`.
  """
  def save_read_link(user, token) do
    Repo.transact(fn ->
      with {:ok, link, document} <- get_link(token, :viewer) do
        insert_reception(user, link)
        {:ok, document}
      end
    end)
  end

  @doc "Takes the link to read of `token` out of the documents shared with `user`."
  def unsave_read_link(user, token) when is_binary(token) do
    Repo.delete_all(
      from r in ReceivedLink,
        where:
          r.user_id == ^user.id and
            r.link_id in subquery(
              from s in ShareLink, where: s.token == ^token and s.role == ^:viewer, select: s.id
            )
    )

    :ok
  end

  @doc "Whether `user` saved the link to read of `token`."
  def saved_read_link?(user, token) when is_binary(token) do
    Repo.exists?(
      from r in ReceivedLink,
        join: s in ShareLink,
        on: s.id == r.link_id,
        where: r.user_id == ^user.id and s.token == ^token and s.role == ^:viewer
    )
  end

  def saved_read_link?(_user, _token), do: false

  @doc """
  The document `user` reaches the document of `document_id` through, by a
  link to write they received: it or its nearest ancestor with one,
  `%{document_id, title}`, or `nil`.
  """
  def link_access_source(user, document_id) do
    with {:ok, id} <- Ecto.UUID.cast(document_id),
         {_reception_id, source_id, title} <- nearest_reception(user, id) do
      %{document_id: source_id, title: title}
    else
      _ -> nil
    end
  end

  @doc """
  `user` leaves the access a link gave them to the document of
  `document_id`: the link to write received on it or its nearest ancestor
  (see `link_access_source/2`), else the link to read saved on it. They
  keep a role given otherwise, as a member. `:ok` or `{:error, :not_found}`.
  """
  def leave_link_access(user, document_id) do
    result =
      case Ecto.UUID.cast(document_id) do
        {:ok, id} -> Repo.transact(fn -> delete_nearest_reception(user, id) end)
        :error -> {:error, :not_found}
      end

    case result do
      {:ok, {:write, source_id, subtree_ids}} ->
        Queries.broadcast_access_reloaded_ids(subtree_ids)
        Queries.broadcast_share_links_changed(source_id)
        :ok

      {:ok, :read} ->
        :ok

      error ->
        error
    end
  end

  @doc """
  `user` leaves the link to write they received directly on the document of
  `document_id`. Unlike `leave_link_access/2`, this never touches a saved
  link to read or a link received on an ancestor. `:ok` or `{:error, :not_found}`.
  """
  def leave_write_link(user, document_id) do
    result =
      case Ecto.UUID.cast(document_id) do
        {:ok, id} ->
          Repo.transact(fn ->
            links =
              from s in ShareLink,
                where: s.document_id == ^id and s.role == ^:editor,
                select: s.id

            case Repo.delete_all(
                   from r in ReceivedLink,
                     where: r.user_id == ^user.id and r.link_id in subquery(links)
                 ) do
              {0, _} -> {:error, :not_found}
              _deleted -> {:ok, {id, Queries.live_subtree_ids(id)}}
            end
          end)

        :error ->
          {:error, :not_found}
      end

    case result do
      {:ok, {id, subtree_ids}} ->
        Queries.broadcast_access_reloaded_ids(subtree_ids)
        Queries.broadcast_share_links_changed(id)
        :ok

      error ->
        error
    end
  end

  @doc """
  Among `ids`, those of the documents `user` reaches through a link to write
  received on them or an ancestor: a `MapSet`.
  """
  def linked_document_ids(_user, []), do: MapSet.new()

  def linked_document_ids(user, ids) do
    from(d in Document,
      where: d.id in ^ids and linked_up(d.id, d.parent_id, d.owner_id, ^user.id),
      select: d.id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Among `ids`, those of the documents whose link to write `user` received
  on them directly, which they can leave from the list (see
  `leave_link_access/2`): a `MapSet`.
  """
  def direct_link_document_ids(_user, []), do: MapSet.new()

  def direct_link_document_ids(user, ids) do
    from(r in ReceivedLink,
      join: s in ShareLink,
      on: s.id == r.link_id,
      where: r.user_id == ^user.id and s.role == ^:editor and s.document_id in ^ids,
      select: s.document_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  The documents of the links to read `user` saved (see `save_read_link/2`),
  out of the trash, that they cannot read through a role, the last updated
  first, at most `limit` (`nil`: all): each with `link_token`, `via_link`
  and the role `:viewer`.
  """
  def list_saved_read_links(user, limit \\ nil) do
    fields = Queries.listed_fields()

    query =
      from r in ReceivedLink,
        join: s in ShareLink,
        on: s.id == r.link_id,
        join: d in Document,
        on: d.id == s.document_id,
        where:
          r.user_id == ^user.id and s.role == ^:viewer and is_nil(d.deleted_at) and
            not readable_up(d.id, d.parent_id, d.owner_id, ^user.id),
        order_by: [desc: d.updated_at],
        select: {struct(d, ^fields), s.token}

    query = if limit, do: limit(query, ^limit), else: query

    for {document, token} <- Repo.all(query),
        do: %{document | link_token: token, via_link: true, role: :viewer}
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

  defp inherited_accesses(%Document{parent_id: nil}, _user), do: []

  defp inherited_accesses(%Document{parent_id: parent_id} = document, user) do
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

    ancestors =
      from(c in "ancestors", join: d in Document, as: :ancestor, on: d.id == c.id)
      |> recursive_ctes(true)
      |> with_cte("ancestors", as: ^union_all(first, ^next))

    owners =
      ancestors
      |> join(:inner, [ancestor: d], u in User, on: u.id == d.owner_id)
      |> select([c, d, u], {u.id, u.email, ^owner_rank, c.depth, d.id, d.title})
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

    readable = MapSet.new(Tree.list_ancestors(user, document), & &1.id)

    (owners ++ members)
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.map(fn {user_id, accesses} ->
      # the best role, from the nearest ancestor
      {_, email, rank, _, id, title} =
        Enum.min_by(accesses, fn {_, _, rank, depth, _, _} -> {-rank, depth} end)

      from = if MapSet.member?(readable, id), do: %{id: id, title: title}
      %{user_id: user_id, email: email, role: Queries.role(rank), from: from}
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

  defp member_by_user(document_id, user_id) do
    Repo.one!(
      from m in Membership,
        join: u in assoc(m, :user),
        where: m.document_id == ^document_id and m.user_id == ^user_id,
        select: %{id: m.id, user_id: u.id, email: u.email, role: m.role}
    )
  end

  defp member_by_id(membership_id) do
    Repo.one!(
      from m in Membership,
        join: u in assoc(m, :user),
        where: m.id == ^membership_id,
        select: %{id: m.id, user_id: u.id, email: u.email, role: m.role}
    )
  end

  # The link of `role` of the document of `document_id` removed, with its
  # receptions (as ON DELETE CASCADE would, without relying on it). Returns
  # the number of deleted receptions so callers can skip subtree reloads when
  # nobody had joined the link.
  defp delete_link(document_id, role) do
    links =
      from s in ShareLink,
        where: s.document_id == ^document_id and s.role == ^role,
        select: s.id

    {deleted_receptions, _} =
      Repo.delete_all(from r in ReceivedLink, where: r.link_id in subquery(links))

    Repo.delete_all(from s in ShareLink, where: s.document_id == ^document_id and s.role == ^role)
    deleted_receptions
  end

  # A link to write gives its role to the sub-documents too: when any
  # receptions were revoked, their DocServers and open LiveViews read their
  # roles again (using the subtree ids captured inside the revoking
  # transaction). A link to read affects only the document itself.
  defp broadcast_link_changed(document_id, :editor, subtree_ids) do
    Queries.broadcast_access_reloaded_ids(subtree_ids)
    Queries.broadcast_share_links_changed(document_id)
  end

  defp broadcast_link_changed(document_id, :viewer, _subtree_ids) do
    Queries.broadcast_access_reloaded(document_id)
    Queries.broadcast_share_links_changed(document_id)
  end

  # Received write-link editors on `document_id` excluding users who already
  # have edit/owner rights independently of this link (owners, explicit editor
  # members in the ancestor chain, or received write links on strict ancestors).
  defp effective_link_editors_query(document_id) do
    chain = Enum.map(Queries.chain_ids(document_id), &elem(&1, 0))
    strict_ancestors = List.delete(chain, document_id)

    owners = Repo.all(from d in Document, where: d.id in ^chain, select: d.owner_id)

    members =
      Repo.all(
        from m in Membership,
          where: m.document_id in ^chain and m.role == ^:editor,
          select: m.user_id
      )

    ancestor_link_editors =
      case strict_ancestors do
        [] ->
          []

        ancestors ->
          Repo.all(
            from r in ReceivedLink,
              join: s in ShareLink,
              on: s.id == r.link_id,
              where: s.document_id in ^ancestors and s.role == ^:editor,
              select: r.user_id
          )
      end

    excluded = Enum.uniq(owners ++ members ++ ancestor_link_editors)

    from r in ReceivedLink,
      join: s in ShareLink,
      on: s.id == r.link_id,
      join: u in User,
      on: u.id == r.user_id,
      where: s.document_id == ^document_id and s.role == ^:editor and r.user_id not in ^excluded
  end

  defp insert_reception(user, link) do
    now = DateTime.utc_now()

    Repo.insert!(
      %ReceivedLink{link_id: link.id, user_id: user.id, opened_at: now},
      on_conflict: [set: [opened_at: now]],
      conflict_target: [:link_id, :user_id]
    )
  end

  # What a link to write gives `user` on `document`: nothing more to an owner
  # or an editor already.
  defp status(user, document) do
    case Queries.get_document(user, document.id) do
      {:ok, %{role: :owner}} -> :owner
      {:ok, %{role: :editor}} -> :editor
      _ -> :join
    end
  end

  # The reception of a link to write by `user` on the document of `id` or
  # its nearest ancestor having one: `{reception_id, document_id, title}`.
  defp nearest_reception(user, id) do
    from(c in "chain",
      join: s in ShareLink,
      on: s.document_id == c.id and s.role == ^:editor,
      join: r in ReceivedLink,
      on: r.link_id == s.id and r.user_id == ^user.id,
      join: d in Document,
      on: d.id == c.id,
      order_by: c.depth,
      limit: 1,
      select: {r.id, d.id, d.title}
    )
    |> Queries.with_chain(id)
    |> Repo.one()
  end

  defp delete_nearest_reception(user, id) do
    case nearest_reception(user, id) do
      {reception_id, source_id, _title} ->
        Repo.delete_all(from r in ReceivedLink, where: r.id == ^reception_id)
        {:ok, {:write, source_id, Queries.live_subtree_ids(source_id)}}

      nil ->
        saved =
          from s in ShareLink,
            where: s.document_id == ^id and s.role == ^:viewer,
            select: s.id

        case Repo.delete_all(
               from r in ReceivedLink,
                 where: r.user_id == ^user.id and r.link_id in subquery(saved)
             ) do
          {0, _} -> {:error, :not_found}
          _deleted -> {:ok, :read}
        end
    end
  end

  defp nearest_ancestor_write_link(_user, %Document{parent_id: nil}), do: nil

  defp nearest_ancestor_write_link(user, %Document{parent_id: parent_id} = document) do
    nearest =
      from(c in "chain",
        join: s in ShareLink,
        on: s.document_id == c.id and s.role == ^:editor,
        join: d in Document,
        on: d.id == c.id,
        order_by: c.depth,
        limit: 1,
        select: {d.id, d.title}
      )
      |> Queries.with_chain(parent_id)
      |> Repo.one()

    case nearest do
      nil ->
        nil

      {id, title} ->
        readable = MapSet.new(Tree.list_ancestors(user, document), & &1.id)

        %{
          from: if(MapSet.member?(readable, id), do: %{id: id, title: title}),
          editors_count: Repo.aggregate(effective_link_editors_query(id), :count)
        }
    end
  end

  # 144 random bits, in the URL's alphabet.
  defp new_token, do: 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
end
