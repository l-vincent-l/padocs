defmodule Padocs.Document.LinkAccessRightsTest do
  @moduledoc """
  The links to write as a source of role, in every way a role is read: by
  walking up the ancestors (`get_document/2`, `readable/2`), by listing the
  accesses (`readable_by/1`), for a DocServer (`access_rights/1`), and in
  the tree (see ADR 0014 and 0023).
  """
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.{Document, Queries}
  alias Padocs.Fixtures
  alias Padocs.SqliteRepo, as: Repo

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    root = Fixtures.create_document!(owner, %{title: "Racine"})
    {:ok, child} = Padocs.Document.create_sub_document(owner, root.id)
    {:ok, grandchild} = Padocs.Document.create_sub_document(owner, child.id)
    %{owner: owner, user: register_user(), root: root, child: child, grandchild: grandchild}
  end

  # The role of `user` on `document`, read in each way: they must agree.
  defp roles(user, document) do
    walked =
      case Padocs.Document.get_document(user, document.id) do
        {:ok, %{role: role}} -> role
        {:error, _} -> nil
      end

    listed =
      user
      |> Padocs.Document.list_documents()
      |> Enum.find_value(&(&1.id == document.id && &1.role))

    readable? =
      from(d in Document, as: :document, where: d.id == ^document.id)
      |> Queries.readable(user)
      |> Repo.exists?()

    rights =
      case Padocs.Document.access_rights(document.id) do
        {:ok, roles} -> Map.get(roles, user.id)
        :error -> nil
      end

    assert walked == (listed || nil)
    assert walked == rights
    assert readable? == (walked != nil)
    walked
  end

  test "a link on the root gives the editor role down the tree", %{
    owner: owner,
    user: user,
    root: root,
    child: child,
    grandchild: grandchild
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, root))

    for document <- [root, child, grandchild], do: assert(roles(user, document) == :editor)
  end

  test "a link on a sub-document gives it and below, not above", %{
    owner: owner,
    user: user,
    root: root,
    child: child,
    grandchild: grandchild
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))

    assert roles(user, root) == nil
    assert roles(user, child) == :editor
    assert roles(user, grandchild) == :editor
  end

  test "the best of a membership and a link", %{
    owner: owner,
    user: user,
    root: root,
    child: child,
    grandchild: grandchild
  } do
    # a viewer member of the root, editor through the link of the child
    Fixtures.share!(owner, root, user, :viewer)
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))

    assert roles(user, root) == :viewer
    assert roles(user, child) == :editor
    assert roles(user, grandchild) == :editor

    # the link gone, the membership stays
    :ok = Padocs.Document.disable_link(owner, child.id, :editor)
    assert roles(user, child) == :viewer
    assert roles(user, grandchild) == :viewer
  end

  test "a link where there is no membership, beside documents with one", %{
    owner: owner,
    user: user,
    root: root,
    child: child,
    grandchild: grandchild
  } do
    # a membership lower down, none on the documents with the link: each
    # source's missing row must not hide the other (SQLite's max(a, NULL))
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, root))
    Fixtures.share!(owner, grandchild, user, :viewer)

    assert roles(user, root) == :editor
    assert roles(user, child) == :editor
    assert roles(user, grandchild) == :editor
  end

  test "an owner keeps owning, whatever the links", %{owner: owner, root: root, child: child} do
    Fixtures.write_link!(owner, root)

    assert roles(owner, root) == :owner
    assert roles(owner, child) == :owner
  end

  test "a link to read gives no role", %{owner: owner, user: user, root: root} do
    {:ok, _document} = Padocs.Document.save_read_link(user, Fixtures.read_link!(owner, root))

    assert roles(user, root) == nil
  end

  test "a link not accepted gives nothing", %{owner: owner, user: user, root: root} do
    _token = Fixtures.write_link!(owner, root)

    assert roles(user, root) == nil
  end

  test "the tree shows the roles through a link", %{
    owner: owner,
    user: user,
    root: root,
    child: child,
    grandchild: grandchild
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))

    # the children of a document read, the parent only viewed: the link on
    # the child itself
    Fixtures.share!(owner, root, user, :viewer)
    [listed] = Padocs.Document.list_children(user, [%{root | role: :viewer}])
    assert listed.id == child.id
    assert listed.role == :editor

    [listed] = Padocs.Document.list_children(user, [%{child | role: :editor}])
    assert listed.id == grandchild.id
    assert listed.role == :editor

    # the ancestors: the root viewed, the child edited through its link
    root_id = root.id
    child_id = child.id

    assert [%{id: ^root_id, role: :viewer}, %{id: ^child_id, role: :editor}] =
             Padocs.Document.list_ancestors(user, grandchild)
  end

  test "the ancestors readable through a link only", %{
    owner: owner,
    user: user,
    child: child,
    grandchild: grandchild
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))

    assert [%{id: id, role: :editor}] = Padocs.Document.list_ancestors(user, grandchild)
    assert id == child.id
  end

  test "the users' ranks and the broadcasts of a member follow the link", %{
    owner: owner,
    user: user,
    root: root,
    child: child
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))
    member = Fixtures.share!(owner, root, user, :editor)
    child_id = child.id
    user_id = user.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Padocs.Document.members_topic(child_id))

    :ok = Padocs.Document.remove_member(owner, member.id)

    # removed as a member, still an editor of the child through the link
    assert_receive {:member_changed, ^child_id, ^user_id, :editor}
    assert Queries.user_ranks(user.id, [root.id, child.id]) == %{child.id => 2}
  end

  test "the documents in the trash keep no role", %{owner: owner, user: user, root: root} do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, root))
    :ok = Padocs.Document.trash_document(owner, root.id)

    assert roles(user, root) == nil
    assert Padocs.Document.link_access_source(user, root.id) == nil
  end
end
