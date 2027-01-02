defmodule Padocs.Document.TreeMoveLinksTest do
  @moduledoc """
  A move changes the roles the links to write give: those of the new parent
  come, those of the old one go, those in the moved subtree stay.
  """
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Fixtures

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    user = register_user()
    linked = Fixtures.create_document!(owner, %{title: "Avec lien"})
    other = Fixtures.create_document!(owner, %{title: "Sans lien"})
    moved = Fixtures.create_document!(owner, %{title: "Déplacé"})
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, linked))
    %{owner: owner, user: user, linked: linked, other: other, moved: moved}
  end

  test "under a document with a link, its editors edit it", %{
    owner: owner,
    user: user,
    linked: linked,
    moved: moved
  } do
    id = moved.id
    user_id = user.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))

    {:ok, _document} = Document.move_document(owner, moved.id, linked.id)

    assert_receive {:member_changed, ^id, ^user_id, :editor}
    assert {:ok, %{role: :editor}} = Document.get_document(user, moved.id)
  end

  test "out of it, they no longer do", %{
    owner: owner,
    user: user,
    linked: linked,
    other: other,
    moved: moved
  } do
    {:ok, _document} = Document.move_document(owner, moved.id, linked.id)
    id = moved.id
    user_id = user.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))

    {:ok, _document} = Document.move_document(owner, moved.id, other.id)

    assert_receive {:member_changed, ^id, ^user_id, nil}
    assert {:error, :not_found} = Document.get_document(user, moved.id)
  end

  test "a link inside the moved subtree keeps its editors", %{
    owner: owner,
    user: user,
    linked: linked,
    other: other,
    moved: moved
  } do
    # the user is an editor of the child through its own link, then of the
    # moved document through the new parent's
    {:ok, child} = Document.create_sub_document(owner, moved.id)
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))
    {:ok, _document} = Document.move_document(owner, moved.id, linked.id)
    id = moved.id
    child_id = child.id
    user_id = user.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child_id))

    {:ok, _document} = Document.move_document(owner, moved.id, other.id)

    # the moved document is lost, not the child, whose link stays
    assert_receive {:member_changed, ^id, ^user_id, nil}
    refute_received {:member_changed, ^child_id, ^user_id, _role}
    assert {:error, :not_found} = Document.get_document(user, moved.id)
    assert {:ok, %{role: :editor}} = Document.get_document(user, child.id)
  end
end
