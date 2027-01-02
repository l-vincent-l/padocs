defmodule Padocs.Document.PublicLinkTest do
  @moduledoc "The link to read a document, public (see ADR 0014)."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Fixtures

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Notes"})}
  end

  test "a document has no link to read at first", %{owner: owner, document: document} do
    assert {:ok, %{viewer: nil, editor: nil}} = Document.share_links(owner, document.id)
    assert Document.read_link_token(document.id) == nil
  end

  test "the owner gives a link, which reads the document", %{owner: owner, document: document} do
    assert {:ok, %{role: :viewer, token: token} = link} =
             Document.enable_link(owner, document.id, :viewer)

    assert byte_size(token) >= 24
    assert link.created_by_id == owner.id

    assert {:ok, %{viewer: %{token: ^token}, editor: nil}} =
             Document.share_links(owner, document.id)

    assert Document.read_link_token(document.id) == token

    assert {:ok, public} = Document.get_public_document(token)
    assert public.id == document.id
    assert public.title == "Notes"
    assert public.role == :viewer
  end

  test "a new link replaces the previous one", %{owner: owner, document: document} do
    old = Fixtures.read_link!(owner, document)
    new = Fixtures.read_link!(owner, document)

    assert old != new
    assert {:error, :not_found} = Document.get_public_document(old)
    assert {:ok, _} = Document.get_public_document(new)
  end

  test "a link removed no longer reads it", %{owner: owner, document: document} do
    token = Fixtures.read_link!(owner, document)
    assert :ok = Document.disable_link(owner, document.id, :viewer)

    assert {:error, :not_found} = Document.get_public_document(token)
    assert {:ok, %{viewer: nil}} = Document.share_links(owner, document.id)
  end

  test "the change is broadcast to the document's DocServer and pages",
       %{owner: owner, document: document} do
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(document.id))
    id = document.id

    _token = Fixtures.read_link!(owner, document)
    assert_receive {:access_reloaded, ^id}
    assert_receive {:share_links_changed, ^id}

    :ok = Document.disable_link(owner, id, :viewer)
    assert_receive {:access_reloaded, ^id}
    assert_receive {:share_links_changed, ^id}
  end

  test "only who may share it gives or sees a link", %{owner: owner, document: document} do
    editor = register_user()
    viewer = register_user()
    Fixtures.share!(owner, document, editor, :editor)
    Fixtures.share!(owner, document, viewer, :viewer)
    _token = Fixtures.read_link!(owner, document)

    for user <- [editor, viewer, register_user()] do
      assert {:error, :forbidden} = Document.enable_link(user, document.id, :viewer)
      assert {:error, :forbidden} = Document.disable_link(user, document.id, :viewer)
      assert {:error, :forbidden} = Document.share_links(user, document.id)
    end
  end

  test "an unknown role gives no link", %{owner: owner, document: document} do
    assert {:error, :forbidden} = Document.enable_link(owner, document.id, :owner)
    assert {:error, :forbidden} = Document.disable_link(owner, document.id, "viewer")
  end

  test "the owner of a parent gives a sub-document a link", %{owner: owner, document: document} do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    member = register_user()
    Fixtures.share!(owner, document, member, :editor)

    token = Fixtures.read_link!(owner, child)
    assert {:ok, %{id: id}} = Document.get_public_document(token)
    assert id == child.id
    # a link of the parent does not read its sub-documents
    parent_token = Fixtures.read_link!(owner, document)
    assert {:ok, %{id: parent_id}} = Document.get_public_document(parent_token)
    assert parent_id == document.id
    assert Document.read_link_token(child.id) == token
  end

  test "a document in the trash is not read by its link", %{owner: owner, document: document} do
    token = Fixtures.read_link!(owner, document)
    :ok = Document.trash_document(owner, document.id)

    assert {:error, :not_found} = Document.get_public_document(token)
    assert Document.read_link_token(document.id) == nil

    {:ok, _} = Document.restore_document(owner, document.id)
    assert {:ok, _} = Document.get_public_document(token)
  end

  test "the token of a link to write does not read the document",
       %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)

    assert {:error, :not_found} = Document.get_public_document(token)
    assert Document.read_link_token(document.id) == nil
  end

  test "an empty or unknown token reads nothing" do
    assert {:error, :not_found} = Document.get_public_document("")
    assert {:error, :not_found} = Document.get_public_document("unknown")
    assert {:error, :not_found} = Document.get_public_document(nil)
    assert Document.read_link_token("not-a-uuid") == nil
  end
end
