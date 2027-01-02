defmodule Padocs.Document.TrashLinksTest do
  @moduledoc "The trash and the links: their editors told, their access gone, then back."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Fixtures

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    user = register_user()
    document = Fixtures.create_document!(owner, %{title: "Partagé"})
    {:ok, child} = Document.create_sub_document(owner, document.id)
    token = Fixtures.write_link!(owner, document)
    Fixtures.join_write_link!(user, token)
    %{owner: owner, user: user, document: document, child: child, token: token}
  end

  test "the editors through a link are told it went to the trash", %{
    owner: owner,
    user: user,
    document: document,
    child: child
  } do
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.user_topic(user.id))
    id = document.id
    child_id = child.id

    :ok = Document.trash_document(owner, document.id)

    assert_receive {:document_deleted, ^id}
    assert_receive {:document_deleted, ^child_id}
  end

  test "its DocServers read the roles again", %{owner: owner, document: document, child: child} do
    id = document.id
    child_id = child.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child_id))

    :ok = Document.trash_document(owner, document.id)

    assert_receive {:access_reloaded, ^id}
    assert_receive {:access_reloaded, ^child_id}
  end

  test "in the trash, no access nor link; restored, both come back", %{
    owner: owner,
    user: user,
    document: document,
    child: child,
    token: token
  } do
    :ok = Document.trash_document(owner, document.id)

    assert {:error, :not_found} = Document.get_document(user, document.id)
    assert {:error, :not_found} = Document.get_document(user, child.id)
    assert {:error, :not_found} = Document.get_link(token, :editor)
    assert Document.list_shared_documents(user) == []
    # an editor through a link owns nothing: not in their trash
    assert Document.list_trash(user) == []

    {:ok, _document} = Document.restore_document(owner, document.id)

    assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)
    assert {:ok, %{role: :editor}} = Document.get_document(user, child.id)
  end

  test "an editor through a link cannot put it in the trash", %{user: user, document: document} do
    assert {:error, :forbidden} = Document.trash_document(user, document.id)
  end

  test "an empty document deleted tells its editors through a link", %{
    owner: owner,
    user: user
  } do
    empty = Fixtures.create_document!(owner, %{})
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, empty))
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.user_topic(user.id))
    id = empty.id

    assert :deleted = Document.delete_empty_document(empty.id)

    assert_receive {:document_deleted, ^id}
  end
end
