defmodule Padocs.Document.Sharing do
  @moduledoc """
  Document members, inherited access listings, and public share links.
  """
  import Ecto.Query
  # The messages of the changesets, translated where shown (see
  # PadocsWeb.CoreComponents.translate_error/1)
  use Gettext, backend: PadocsWeb.Gettext

  alias Ecto.Changeset
  alias Padocs.Accounts
  alias Padocs.Accounts.User
  alias Padocs.Document.{Document, Membership, Policy, Queries, Tree}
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
           Queries.authorized(document_id, owner, :share, fn document ->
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
    case Queries.authorized_read(document_id, owner, :share, &{:ok, members(&1.id)}) do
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
           document_id,
           user,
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
               {:ok, document} <- Queries.get_document(membership.document_id, owner),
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
               {:ok, document} <- Queries.get_document(membership.document_id, owner),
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

  ## Public link

  @doc """
  The token of the public link of the document of `id`, `nil` without one:
  `{:ok, token}`, or `{:error, :forbidden}` unless `user` may share it.
  """
  def public_link_token(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {%Document{public_token: token}, rank} when is_integer(rank) <-
           from(d in Document, as: :document, where: d.id == ^id and is_nil(d.deleted_at))
           |> Queries.role_up(user, [:public_token])
           |> Repo.one(),
         true <- Policy.can?(Queries.role(rank), :share) do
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

  @doc """
  The document whose public link has `token`, as a viewer reads it:
  `{:ok, document}`, or `{:error, :not_found}`, also when in the trash.
  """
  def get_public_document(token) when is_binary(token) and token != "" do
    fields = Queries.listed_fields()

    case Repo.one(
           from d in Document,
             where: d.public_token == ^token and is_nil(d.deleted_at),
             select: struct(d, ^fields)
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

    readable = MapSet.new(Tree.list_ancestors(document, user), & &1.id)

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

  defp put_public_token(user, id, token) do
    with {:ok, document_id} <-
           Queries.authorized(id, user, :share, fn document ->
             Repo.update_all(from(d in Document, where: d.id == ^document.id),
               set: [public_token: token]
             )

             {:ok, document.id}
           end) do
      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Queries.members_topic(document_id),
        {:public_link_changed, document_id, token}
      )

      {:ok, token}
    end
  end

  # 144 random bits, in the URL's alphabet.
  defp new_public_token,
    do: 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
end
