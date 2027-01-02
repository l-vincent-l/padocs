defmodule Padocs.Document.ShareLinksTest do
  @moduledoc "The link to write a document, and the two links together (see ADR 0014)."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.ReceivedLink
  alias Padocs.Fixtures
  alias Padocs.SqliteRepo, as: Repo

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Plan"})}
  end

  test "the two links are independent", %{owner: owner, document: document} do
    read = Fixtures.read_link!(owner, document)
    write = Fixtures.write_link!(owner, document)
    editor = register_user()
    Fixtures.join_write_link!(editor, write)

    assert read != write

    assert {:ok, %{viewer: %{token: ^read}, editor: %{token: ^write}}} =
             Document.share_links(owner, document.id)

    # renewing the one to read keeps the one to write and its editors
    _new_read = Fixtures.read_link!(owner, document)
    assert {:ok, _link, _document} = Document.get_link(write, :editor)
    assert {:ok, %{role: :editor}} = Document.get_document(editor, document.id)

    # removing the one to write keeps the one to read
    :ok = Document.disable_link(owner, document.id, :editor)
    assert Document.read_link_token(document.id) != nil
    assert {:error, :not_found} = Document.get_document(editor, document.id)
  end

  test "a token matches only the link of its role", %{owner: owner, document: document} do
    read = Fixtures.read_link!(owner, document)
    write = Fixtures.write_link!(owner, document)

    assert {:ok, %{role: :editor}, %{id: id}} = Document.get_link(write, :editor)
    assert id == document.id
    assert {:error, :not_found} = Document.get_link(write, :viewer)
    assert {:error, :not_found} = Document.get_link(read, :editor)
    assert {:error, :not_found} = Document.get_link("", :editor)
    assert {:error, :not_found} = Document.get_link(nil, :editor)
    assert {:error, :not_found} = Document.get_link(write, :owner)
  end

  test "the status of a link changes nothing", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    user = register_user()

    assert {:ok, %{id: id}, :join} = Document.write_link_status(user, token)
    assert id == document.id
    assert {:ok, _document, :owner} = Document.write_link_status(owner, token)
    assert Repo.aggregate(ReceivedLink, :count) == 0
    assert {:error, :not_found} = Document.get_document(user, document.id)
    assert {:error, :not_found} = Document.write_link_status(user, "unknown")
  end

  test "accepting a link makes an editor, of the sub-documents too", %{
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    token = Fixtures.write_link!(owner, document)
    user = register_user()

    assert {:ok, %{id: id, role: :editor}, :received} = Document.receive_write_link(user, token)
    assert id == document.id
    assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)
    assert {:ok, %{role: :editor}} = Document.get_document(user, child.id)
    assert {:ok, _document, :editor} = Document.write_link_status(user, token)

    # a second time changes nothing but when it was opened
    assert {:ok, _document, :editor} = Document.receive_write_link(user, token)
    assert Repo.aggregate(ReceivedLink, :count) == 1
  end

  test "an owner, or an editor already, receives nothing", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    member = register_user()
    Fixtures.share!(owner, document, member, :editor)

    assert {:ok, _document, :owner} = Document.receive_write_link(owner, token)
    assert {:ok, _document, :editor} = Document.receive_write_link(member, token)
    assert Repo.aggregate(ReceivedLink, :count) == 0
  end

  test "a viewer member becomes an editor through the link", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    viewer = register_user()
    Fixtures.share!(owner, document, viewer, :viewer)

    assert {:ok, _document, :received} = Document.receive_write_link(viewer, token)
    assert {:ok, %{role: :editor}} = Document.get_document(viewer, document.id)
  end

  test "an unconfirmed account may accept the link", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    user = Fixtures.register_user()

    assert {:ok, _document, :received} = Document.receive_write_link(user, token)

    assert {[%{user_id: user_id, confirmed?: false}], 1} =
             Document.list_link_editors(owner, document.id)

    assert user_id == user.id
  end

  test "renewing or removing the link takes its editors away", %{
    owner: owner,
    document: document
  } do
    old = Fixtures.write_link!(owner, document)
    user = register_user()
    Fixtures.join_write_link!(user, old)

    new = Fixtures.write_link!(owner, document)
    assert old != new
    assert {:error, :not_found} = Document.get_link(old, :editor)
    assert {:error, :not_found} = Document.get_document(user, document.id)
    assert Repo.aggregate(ReceivedLink, :count) == 0

    Fixtures.join_write_link!(user, new)
    :ok = Document.disable_link(owner, document.id, :editor)
    assert {:error, :not_found} = Document.get_link(new, :editor)
    assert {:error, :not_found} = Document.get_document(user, document.id)
    assert Repo.aggregate(ReceivedLink, :count) == 0
  end

  test "the changes are broadcast to the subtree when receptions change", %{
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    id = document.id
    child_id = child.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child_id))

    token = Fixtures.write_link!(owner, document)
    assert_receive {:share_links_changed, ^id}
    refute_receive {:access_reloaded, ^child_id}

    Fixtures.join_write_link!(register_user(), token)
    assert_receive {:access_reloaded, ^id}
    assert_receive {:access_reloaded, ^child_id}
    assert_receive {:share_links_changed, ^id}

    :ok = Document.disable_link(owner, id, :editor)
    assert_receive {:access_reloaded, ^id}
    assert_receive {:access_reloaded, ^child_id}
    assert_receive {:share_links_changed, ^id}
  end

  test "only who may share a document gives or sees its links", %{
    owner: owner,
    document: document
  } do
    editor = register_user()
    Fixtures.share!(owner, document, editor, :editor)
    linked = register_user()
    Fixtures.join_write_link!(linked, Fixtures.write_link!(owner, document))

    for user <- [editor, linked, register_user()] do
      assert {:error, :forbidden} = Document.enable_link(user, document.id, :editor)
      assert {:error, :forbidden} = Document.disable_link(user, document.id, :editor)
      assert {:error, :forbidden} = Document.share_links(user, document.id)
      assert Document.list_link_editors(user, document.id) == {[], 0}
      assert Document.inherited_write_link(user, document.id) == nil
    end
  end

  test "the owner of a parent manages the links of a sub-document", %{
    owner: owner,
    document: document
  } do
    other = register_user()
    Fixtures.share!(owner, document, other, :editor)
    {:ok, child} = Document.create_sub_document(other, document.id)

    # the owner of the parent owns the sub-document by inheritance
    assert {:ok, %{role: :editor}} = Document.enable_link(owner, child.id, :editor)
  end

  test "a document in the trash is not joined", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    :ok = Document.trash_document(owner, document.id)
    user = register_user()

    assert {:error, :not_found} = Document.get_link(token, :editor)
    assert {:error, :not_found} = Document.write_link_status(user, token)
    assert {:error, :not_found} = Document.receive_write_link(user, token)

    {:ok, _} = Document.restore_document(owner, document.id)
    assert {:ok, _document, :received} = Document.receive_write_link(user, token)
  end

  describe "editors through the link" do
    test "the last arrived first, at most the limit, with their count", %{
      owner: owner,
      document: document
    } do
      token = Fixtures.write_link!(owner, document)
      users = for _ <- 1..3, do: register_user()
      for user <- users, do: Fixtures.join_write_link!(user, token)

      {editors, 3} = Document.list_link_editors(owner, document.id)
      assert Enum.sort(Enum.map(editors, & &1.user_id)) == Enum.sort(Enum.map(users, & &1.id))
      assert Enum.all?(editors, & &1.confirmed?)

      assert {[_one], 3} = Document.list_link_editors(owner, document.id, 1)
    end

    test "not the owners nor the editor members of the chain", %{
      owner: owner,
      document: document
    } do
      {:ok, child} = Document.create_sub_document(owner, document.id)
      token = Fixtures.write_link!(owner, child)
      linked = register_user()
      member = register_user()
      viewer = register_user()
      Fixtures.join_write_link!(linked, token)
      Fixtures.join_write_link!(member, token)
      Fixtures.join_write_link!(viewer, token)
      # made an editor member of the parent after joining
      Fixtures.share!(owner, document, member, :editor)
      Fixtures.share!(owner, document, viewer, :viewer)

      {editors, 2} = Document.list_link_editors(owner, child.id)
      assert Enum.sort(Enum.map(editors, & &1.user_id)) == Enum.sort([linked.id, viewer.id])
    end

    test "none without a link", %{owner: owner, document: document} do
      assert Document.list_link_editors(owner, document.id) == {[], 0}
    end
  end

  describe "the link to write inherited" do
    test "from the nearest ancestor having one, with its editors", %{
      owner: owner,
      document: document
    } do
      {:ok, child} = Document.create_sub_document(owner, document.id)
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)
      Fixtures.join_write_link!(register_user(), Fixtures.write_link!(owner, document))

      assert Document.inherited_write_link(owner, document.id) == nil

      assert %{from: %{id: id}, editors_count: 1} =
               Document.inherited_write_link(owner, grandchild.id)

      assert id == document.id

      _token = Fixtures.write_link!(owner, child)
      child_id = child.id

      assert %{from: %{id: ^child_id, title: nil}, editors_count: 0} =
               Document.inherited_write_link(owner, grandchild.id)
    end

    test "its title hidden from who cannot read the ancestor", %{
      owner: owner,
      document: document
    } do
      other = register_user()
      {:ok, shared} = Document.create_sub_document(owner, document.id)
      # `other` owns a sub-document of a document they cannot read
      Fixtures.share!(owner, shared, other, :editor)
      {:ok, mine} = Document.create_sub_document(other, shared.id)
      {:ok, _} = Document.move_document(owner, mine.id, document.id)
      _token = Fixtures.write_link!(owner, document)

      assert %{from: nil, editors_count: 0} = Document.inherited_write_link(other, mine.id)
    end
  end
end
