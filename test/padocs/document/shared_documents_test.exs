defmodule Padocs.Document.SharedDocumentsTest do
  @moduledoc "“Shared with me”: the roles of others' documents, and the links to read saved."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Fixtures
  alias Padocs.SqliteRepo, as: Repo

  defp register_user, do: Fixtures.confirmed_user()

  # Its `updated_at` set, to order the list.
  defp dated!(owner, title, seconds_ago) do
    document = Fixtures.create_document!(owner, %{title: title})
    at = DateTime.add(DateTime.utc_now(), -seconds_ago, :second)

    Repo.update_all(from(d in Padocs.Document.Document, where: d.id == ^document.id),
      set: [updated_at: at]
    )

    %{document | updated_at: at}
  end

  setup do
    %{owner: register_user(), user: register_user()}
  end

  test "members, links to write and links to read saved, last updated first", %{
    owner: owner,
    user: user
  } do
    member = dated!(owner, "Membre", 30)
    linked = dated!(owner, "Lien d'écriture", 20)
    saved = dated!(owner, "Lien de lecture", 10)
    _other = dated!(owner, "Pas partagé", 5)
    _own = dated!(user, "À moi", 1)

    Fixtures.share!(owner, member, user, :viewer)
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, linked))
    token = Fixtures.read_link!(owner, saved)
    {:ok, _document} = Document.save_read_link(user, token)

    assert [
             %{id: saved_id, link_token: ^token, via_link: true, role: :viewer},
             %{id: linked_id, link_token: nil, via_link: true, role: :editor},
             %{id: member_id, link_token: nil, via_link: false, role: :viewer}
           ] = Document.list_shared_documents(user)

    assert {saved_id, linked_id, member_id} == {saved.id, linked.id, member.id}

    # at most `limit`, across both
    assert [%{id: ^saved_id}, %{id: ^linked_id}] = Document.list_shared_documents(user, 2)
  end

  test "the sub-documents of a link to write, reached through it", %{owner: owner, user: user} do
    root = dated!(owner, "Racine", 10)
    {:ok, child} = Document.create_sub_document(owner, root.id)
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, root))

    shared = Document.list_shared_documents(user)
    assert Enum.sort(Enum.map(shared, & &1.id)) == Enum.sort([root.id, child.id])
    assert Enum.all?(shared, & &1.via_link)
    assert Document.direct_link_document_ids(user, [root.id, child.id]) == MapSet.new([root.id])
  end

  test "a link to read saved is listed once, not when a role reads it", %{
    owner: owner,
    user: user
  } do
    document = dated!(owner, "Les deux", 10)
    {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, document))
    Fixtures.share!(owner, document, user, :viewer)

    assert [%{id: id, link_token: nil, role: :viewer}] = Document.list_shared_documents(user)
    assert id == document.id
  end

  test "nothing in the trash", %{owner: owner, user: user} do
    saved = dated!(owner, "Lecture", 10)
    linked = dated!(owner, "Écriture", 10)
    {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, saved))
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, linked))

    :ok = Document.trash_document(owner, saved.id)
    :ok = Document.trash_document(owner, linked.id)

    assert Document.list_shared_documents(user) == []
  end

  test "a link to read renewed takes it out", %{owner: owner, user: user} do
    document = dated!(owner, "Lecture", 10)
    {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, document))

    _new = Fixtures.read_link!(owner, document)

    assert Document.list_shared_documents(user) == []
  end

  test "the tags of a document read through a link to read are not seen", %{
    owner: owner,
    user: user
  } do
    document = dated!(owner, "Étiqueté", 10)
    {:ok, _tag} = Document.add_tag(owner, document.id, "secret")
    {:ok, _document} = Document.save_read_link(user, Fixtures.read_link!(owner, document))

    assert Document.visible_tags(user) == []
    assert Document.search_tags(user, "sec") == []
  end

  test "the tags of a document reached through a link to write are", %{
    owner: owner,
    user: user
  } do
    document = dated!(owner, "Étiqueté", 10)
    {:ok, _tag} = Document.add_tag(owner, document.id, "projet")
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))

    assert [%{label: "projet"}] = Document.visible_tags(user)
  end
end
