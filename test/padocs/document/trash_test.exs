defmodule Padocs.Document.TrashTest do
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.Access
  alias Padocs.Fixtures

  setup do
    owner = Fixtures.confirmed_user()
    parent = Fixtures.create_document!(owner, %{title: "Projet"})
    {:ok, child} = Document.create_sub_document(owner, parent.id)
    %{owner: owner, parent: parent, child: child}
  end

  defp ids(documents), do: Enum.map(documents, & &1.id)

  defp subscribe_tagged(tag, topic) do
    parent = self()

    start_supervised!(
      Supervisor.child_spec(
        {Task,
         fn ->
           :ok = Phoenix.PubSub.subscribe(Padocs.PubSub, topic)
           send(parent, {:subscribed, tag})
           forward_messages(parent, tag)
         end},
        id: {:subscriber, tag}
      )
    )

    assert_receive {:subscribed, ^tag}
  end

  defp forward_messages(parent, tag) do
    receive do
      msg ->
        send(parent, {tag, msg})
        forward_messages(parent, tag)
    end
  end

  describe "trash_document/2" do
    test "puts a document and its sub-documents in the trash, read by nobody",
         %{owner: owner, parent: parent, child: child} do
      member = Fixtures.confirmed_user()
      stranger = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, member, :editor)
      subscribe_tagged(:member, Document.user_topic(member.id))
      subscribe_tagged(:stranger, Document.user_topic(stranger.id))
      subscribe_tagged(:public, Document.public_topic(parent.id))

      assert :ok = Document.trash_document(owner, parent.id)

      {parent_id, child_id} = {parent.id, child.id}
      assert_receive {:member, {:document_deleted, ^parent_id}}
      assert_receive {:member, {:document_deleted, ^child_id}}
      assert_receive {:public, {:document_deleted, ^parent_id}}
      refute_receive {:stranger, {:document_deleted, _}}

      for user <- [owner, member] do
        assert {:error, :not_found} = Document.get_document(user, parent.id)
        assert {:error, :not_found} = Document.get_document(user, child.id)
        assert Document.list_documents(user) == []
      end

      # its DocServer refuses it
      assert :not_found = Access.init(child.id)
    end

    test "a running DocServer drops the roles, and gets them back on restore",
         %{owner: owner, parent: parent, child: child} do
      member = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, member, :editor)
      {:ok, rights} = Access.init(child.id)
      assert Access.permission(rights, member) == :write

      :ok = Document.trash_document(owner, parent.id)
      child_id = child.id
      assert_receive {:access_reloaded, ^child_id} = message
      {:ok, rights} = Access.handle_info(message, rights)
      assert Access.permission(rights, member) == :none
      assert Access.permission(rights, owner) == :none

      {:ok, _} = Document.restore_document(owner, parent.id)
      assert_receive {:access_reloaded, ^child_id} = message
      {:ok, rights} = Access.handle_info(message, rights)
      assert Access.permission(rights, member) == :write
    end

    test "a share on an ancestor gives no role to a document in the trash",
         %{owner: owner, parent: parent, child: child} do
      :ok = Document.trash_document(owner, child.id)
      Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child.id))

      newcomer = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, newcomer, :editor)

      child_id = child.id
      refute_receive {:member_changed, ^child_id, _, _}
    end

    test "needs to share the document", %{owner: owner, parent: parent} do
      editor = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, editor, :editor)

      assert {:error, :forbidden} = Document.trash_document(editor, parent.id)
      assert {:ok, _} = Document.get_document(owner, parent.id)
    end
  end

  describe "list_trash/1" do
    test "lists what the user owns or deleted, without the sub-documents gone along",
         %{owner: owner, parent: parent} do
      other = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, other, :editor)
      # owned by `other`, deleted by `owner` along with its parent
      {:ok, theirs} = Document.create_sub_document(other, parent.id)

      :ok = Document.trash_document(owner, parent.id)

      assert ids(Document.list_trash(owner)) == [parent.id]
      assert Document.list_trash(other) == []
      refute theirs.id in ids(Document.list_trash(other))
    end
  end

  describe "who can restore or delete for good" do
    test "the owner by inheritance who deleted it loses the trash with the right",
         %{owner: owner, parent: parent} do
      alice = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, alice, :editor)
      {:ok, x} = Document.create_sub_document(alice, parent.id)
      {:ok, c} = Document.create_sub_document(alice, x.id)

      # `owner` owns `c` by inheritance, and deletes it
      :ok = Document.trash_document(owner, c.id)
      assert c.id in ids(Document.list_trash(owner))
      assert c.id in ids(Document.list_trash(alice))

      # `x` leaves `parent`: `owner` has no right on `c` any more
      {:ok, _} = Document.move_document(alice, x.id, nil)

      refute c.id in ids(Document.list_trash(owner))
      assert {:error, :not_found} = Document.purge_document(owner, c.id)
      assert {:error, :not_found} = Document.restore_document(owner, c.id)
      :ok = Document.empty_trash(owner)
      assert Padocs.SqliteRepo.get(Document.Document, c.id)

      # its owner still can
      assert {:ok, _} = Document.restore_document(alice, c.id)
    end

    test "an editor or viewer cannot", %{owner: owner, parent: parent} do
      editor = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, editor, :editor)
      :ok = Document.trash_document(owner, parent.id)

      assert Document.list_trash(editor) == []
      assert {:error, :not_found} = Document.purge_document(editor, parent.id)
    end
  end

  describe "restore_document/2" do
    test "brings back the document with the sub-documents deleted along",
         %{owner: owner, parent: parent, child: child} do
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)
      # deleted before, on its own: it stays in the trash
      :ok = Document.trash_document(owner, grandchild.id)
      :ok = Document.trash_document(owner, parent.id)

      assert {:ok, %{deleted_at: nil}} = Document.restore_document(owner, parent.id)

      assert {:ok, _} = Document.get_document(owner, parent.id)
      assert {:ok, _} = Document.get_document(owner, child.id)
      assert {:error, :not_found} = Document.get_document(owner, grandchild.id)
      assert ids(Document.list_trash(owner)) == [grandchild.id]
    end

    test "only from the user's trash", %{owner: owner, parent: parent, child: child} do
      :ok = Document.trash_document(owner, parent.id)
      stranger = Fixtures.confirmed_user()

      assert {:error, :not_found} = Document.restore_document(stranger, parent.id)
      # a sub-document goes back with its parent
      assert {:error, :not_found} = Document.restore_document(owner, child.id)
      assert {:error, :not_found} = Document.restore_document(owner, "nope")
    end
  end

  describe "purge_document/2 and empty_trash/1" do
    test "delete for good", %{owner: owner, parent: parent, child: child} do
      other = Fixtures.create_document!(owner, %{title: "Autre"})
      :ok = Document.trash_document(owner, parent.id)
      :ok = Document.trash_document(owner, other.id)

      assert {:error, :not_found} = Document.purge_document(owner, child.id)
      assert :ok = Document.purge_document(owner, parent.id)
      refute Padocs.SqliteRepo.get(Document.Document, parent.id)
      refute Padocs.SqliteRepo.get(Document.Document, child.id)

      assert :ok = Document.empty_trash(owner)
      assert Document.list_trash(owner) == []
      refute Padocs.SqliteRepo.get(Document.Document, other.id)
    end
  end

  describe "the lists of the search" do
    test "recent documents, the last opened first, still readable",
         %{owner: owner, parent: parent, child: child} do
      other = Fixtures.create_document!(owner, %{title: "Autre"})

      for document <- [child, other, parent], do: Document.opened(owner, document)
      assert ids(Document.list_recent_documents(owner)) == [parent.id, other.id, child.id]

      Document.opened(owner, child)
      assert ids(Document.list_recent_documents(owner, 2)) == [child.id, parent.id]

      :ok = Document.trash_document(owner, other.id)
      refute other.id in ids(Document.list_recent_documents(owner))
    end

    test "own and shared documents", %{owner: owner, parent: parent, child: child} do
      member = Fixtures.confirmed_user()
      Fixtures.share!(owner, parent, member, :editor)
      {:ok, theirs} = Document.create_sub_document(member, parent.id)
      own = Fixtures.create_document!(member, %{title: "À moi"})

      assert Enum.sort(ids(Document.list_own_documents(member))) ==
               Enum.sort([theirs.id, own.id])

      assert Enum.sort(ids(Document.list_shared_documents(member))) ==
               Enum.sort([parent.id, child.id])

      assert [%{role: :editor} | _] = Document.list_shared_documents(member)
    end
  end
end
