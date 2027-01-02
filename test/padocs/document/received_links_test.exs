defmodule Padocs.Document.ReceivedLinksTest do
  @moduledoc "The links received: saved to read, accepted to write, and left (see ADR 0014)."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.ReceivedLink
  alias Padocs.Fixtures
  alias Padocs.SqliteRepo, as: Repo

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()

    %{
      owner: owner,
      user: register_user(),
      document: Fixtures.create_document!(owner, %{title: "Plan"})
    }
  end

  describe "a link to read saved" do
    test "is kept, once, and taken out", %{owner: owner, user: user, document: document} do
      token = Fixtures.read_link!(owner, document)

      refute Document.saved_read_link?(user, token)
      assert {:ok, %{id: id}} = Document.save_read_link(user, token)
      assert id == document.id
      assert {:ok, _document} = Document.save_read_link(user, token)
      assert Repo.aggregate(ReceivedLink, :count) == 1
      assert Document.saved_read_link?(user, token)

      assert :ok = Document.unsave_read_link(user, token)
      refute Document.saved_read_link?(user, token)
      assert Repo.aggregate(ReceivedLink, :count) == 0
    end

    test "gives no role", %{owner: owner, user: user, document: document} do
      {:ok, child} = Document.create_sub_document(owner, document.id)
      {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, document))

      assert {:error, :not_found} = Document.get_document(user, document.id)
      assert {:error, :not_found} = Document.get_document(user, child.id)
      assert Document.list_documents(user) == []
      assert Document.access_rights(document.id) == {:ok, %{owner.id => :owner}}
      assert Document.link_access_source(user, document.id) == nil
    end

    test "not with the token of a link to write", %{owner: owner, user: user, document: document} do
      token = Fixtures.write_link!(owner, document)

      assert {:error, :not_found} = Document.save_read_link(user, token)
      refute Document.saved_read_link?(user, token)
      assert :ok = Document.unsave_read_link(user, token)
      assert {:error, :not_found} = Document.get_document(user, document.id)
    end

    test "goes with its link, renewed or removed", %{owner: owner, user: user, document: document} do
      token = Fixtures.read_link!(owner, document)
      {:ok, _document} = Document.save_read_link(user, token)

      new = Fixtures.read_link!(owner, document)
      refute Document.saved_read_link?(user, token)

      {:ok, _document} = Document.save_read_link(user, new)
      :ok = Document.disable_link(owner, document.id, :viewer)
      assert Repo.aggregate(ReceivedLink, :count) == 0
    end

    test "is left from its document", %{owner: owner, user: user, document: document} do
      token = Fixtures.read_link!(owner, document)
      {:ok, _document} = Document.save_read_link(user, token)

      assert :ok = Document.leave_link_access(user, document.id)
      refute Document.saved_read_link?(user, token)
      assert {:error, :not_found} = Document.leave_link_access(user, document.id)
    end
  end

  describe "a link to write accepted" do
    test "is the source of the access, from the nearest document", %{
      owner: owner,
      user: user,
      document: document
    } do
      {:ok, child} = Document.create_sub_document(owner, document.id)
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)
      # the child's link first: an editor already receives nothing more
      Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))
      Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))

      assert %{document_id: child_id, title: nil} =
               Document.link_access_source(user, grandchild.id)

      assert child_id == child.id

      assert %{document_id: id, title: "Plan"} = Document.link_access_source(user, document.id)
      assert id == document.id
      assert Document.link_access_source(user, "not-a-uuid") == nil
    end

    test "is left from a sub-document: the nearest link goes", %{
      owner: owner,
      user: user,
      document: document
    } do
      {:ok, child} = Document.create_sub_document(owner, document.id)
      Fixtures.join_write_link!(user, Fixtures.write_link!(owner, child))
      Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))
      child_id = child.id
      Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child_id))

      assert :ok = Document.leave_link_access(user, child.id)
      assert_receive {:access_reloaded, ^child_id}
      assert_receive {:share_links_changed, ^child_id}

      # still an editor, through the parent's link
      assert {:ok, %{role: :editor}} = Document.get_document(user, child.id)
      assert :ok = Document.leave_link_access(user, child.id)
      assert {:error, :not_found} = Document.get_document(user, child.id)
      assert {:error, :not_found} = Document.get_document(user, document.id)
      assert {:error, :not_found} = Document.leave_link_access(user, child.id)
    end

    test "left, a role given otherwise stays", %{owner: owner, user: user, document: document} do
      Fixtures.share!(owner, document, user, :viewer)
      Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))
      assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)

      :ok = Document.leave_link_access(user, document.id)
      assert {:ok, %{role: :viewer}} = Document.get_document(user, document.id)
    end

    test "opened again brings it back", %{owner: owner, user: user, document: document} do
      token = Fixtures.write_link!(owner, document)
      Fixtures.join_write_link!(user, token)
      :ok = Document.leave_link_access(user, document.id)

      assert {:ok, _document, :received} = Document.receive_write_link(user, token)
      assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)
    end

    test "left with an invalid id, nothing", %{user: user} do
      assert {:error, :not_found} = Document.leave_link_access(user, "nope")
      assert {:error, :not_found} = Document.leave_link_access(user, Ecto.UUID.generate())
    end
  end

  test "a document deleted for good takes its links and receptions", %{
    owner: owner,
    user: user,
    document: document
  } do
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))
    {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, document))

    :ok = Document.delete_document(document.id)

    assert Repo.aggregate(ReceivedLink, :count) == 0
    assert Repo.aggregate(Padocs.Document.ShareLink, :count) == 0
  end

  test "inherited_write_link and list_link_editors exclude owners, editor members, and ancestor link editors",
       %{owner: owner, document: document} do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    {:ok, grandchild} = Document.create_sub_document(owner, child.id)

    parent_token = Fixtures.write_link!(owner, document)
    child_token = Fixtures.write_link!(owner, child)

    plain_editor = Fixtures.confirmed_user()
    promoted_member = Fixtures.confirmed_user()
    ancestor_link_user = Fixtures.confirmed_user()

    Fixtures.join_write_link!(plain_editor, parent_token)
    Fixtures.join_write_link!(promoted_member, parent_token)
    Fixtures.share!(owner, document, promoted_member, :editor)

    # User who joined child's link AND also joined parent's link
    Fixtures.join_write_link!(ancestor_link_user, child_token)
    Fixtures.join_write_link!(ancestor_link_user, parent_token)

    # On parent: promoted_member is excluded, plain_editor and ancestor_link_user count (2)
    {_editors, 2} = Document.list_link_editors(owner, document.id)
    assert %{editors_count: 2} = Document.inherited_write_link(owner, child.id)

    # On child: ancestor_link_user already has edit access from parent's write link, so excluded
    assert {[], 0} = Document.list_link_editors(owner, child.id)
    assert %{editors_count: 0} = Document.inherited_write_link(owner, grandchild.id)
  end

  test "creating or renewing a write link with zero receptions skips subtree access_reloaded", %{
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    child_id = child.id
    doc_id = document.id
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(child_id))
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(doc_id))

    {:ok, _link} = Document.enable_link(owner, doc_id, :editor)
    assert_receive {:share_links_changed, ^doc_id}
    refute_receive {:access_reloaded, ^child_id}

    # Once someone joins, renewing DOES reload the subtree
    Fixtures.join_write_link!(Fixtures.confirmed_user(), Fixtures.write_link!(owner, document))
    assert_receive {:access_reloaded, ^child_id}

    {:ok, _renewed} = Document.enable_link(owner, doc_id, :editor)
    assert_receive {:access_reloaded, ^child_id}
  end
end
