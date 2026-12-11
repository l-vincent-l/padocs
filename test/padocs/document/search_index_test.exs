defmodule Padocs.Document.SearchIndexTest do
  use Padocs.DataCase

  import ExUnit.CaptureLog

  alias Padocs.Document
  alias Padocs.Document.{History, Search, SearchIndex}
  alias Padocs.Fixtures

  setup do
    user = Fixtures.confirmed_user()
    %{user: user, document: Fixtures.create_document!(user, %{title: "Recette de la tarte"})}
  end

  # The documents changed so far indexed, then the ids of those found.
  defp search(query, user, tag_id \\ nil) do
    :ok = SearchIndex.sync()
    query |> Search.search(user, tag_id) |> Enum.map(& &1.id)
  end

  test "searches the documents of its user", %{user: user, document: document} do
    assert search("tarte", user) == [document.id]
    assert search("gâteau", user) == []
  end

  test "finds the other forms of a word, whatever its accents", %{user: user} do
    statuts = Fixtures.create_document!(user, %{title: "Les statuts de l'association"})
    ecole = Fixtures.create_document!(user, %{title: "Rentrée à l'École"})

    assert search("statut", user) == [statuts.id]
    assert search("ecoles", user) == [ecole.id]
  end

  test "takes apostrophes as word separators, not quotes", %{user: user} do
    statuts = Fixtures.create_document!(user, %{title: "Les statuts de l'association"})

    assert search("l'association", user) == [statuts.id]
  end

  test "finds the words its last word starts", %{user: user} do
    association = Fixtures.create_document!(user, %{title: "Les statuts de l'association"})

    assert search("associa", user) == [association.id]
    assert search("l'Associ", user) == [association.id]
    # only the last word
    assert search("assoc tartelette", user) == []
    # a single letter would find too many words
    assert search("z", user) == []
  end

  test "searches among the documents carrying a tag", %{user: user, document: document} do
    for n <- 1..20, do: Fixtures.create_document!(user, %{title: "Tarte n°#{n}"})
    {:ok, tag} = Document.add_tag(document.id, user, "Desserts")

    # filtered before the 20 best matches are kept
    assert search("tarte", user, tag.id) == [document.id]
    assert search("statuts", user, tag.id) == []
  end

  test "only finds the documents the user can read, before keeping the best", %{
    user: user,
    document: document
  } do
    other = Fixtures.confirmed_user()
    for n <- 1..20, do: Fixtures.create_document!(other, %{title: "Tarte n°#{n}"})

    assert search("tarte", user) == [document.id]

    Fixtures.share!(user, document, other, :viewer)
    assert search("recette", other) == [document.id]
  end

  test "finds the sub-documents of a document shared with the user", %{user: user} do
    other = Fixtures.confirmed_user()
    parent = Fixtures.create_document!(other, %{title: "Cuisine"})
    {:ok, child} = Document.create_sub_document(parent.id, other)
    {:ok, _} = Document.rename_document(child, other, "Tarte au citron")

    assert search("citron", user) == []

    Fixtures.share!(other, parent, user, :viewer)
    assert search("citron", user) == [child.id]
  end

  test "follows the changes of the documents", %{user: user, document: document} do
    {:ok, _} = Document.rename_document(document, user, "Recette du gâteau")
    assert search("gâteau", user) == [document.id]
    assert search("tarte", user) == []

    History.append(document.id, state("Le chat dort"), "Le chat dort")
    assert search("chat", user) == [document.id]

    :ok = Document.delete_document(document.id)
    assert search("gâteau", user) == []
  end

  test "searches nothing for a query of no word", %{user: user} do
    assert search("  ", user) == []
    assert search("( - \"", user) == []
  end

  test "excludes the words after a dash, finds the words in quotes together", %{
    user: user,
    document: document
  } do
    other = Fixtures.create_document!(user, %{title: "La tarte aux pommes"})

    assert search("tarte -pommes", user) == [document.id]
    assert search("-pommes", user) == []
    assert search(~s("tarte aux"), user) == [other.id]
  end

  test "finds the words of the body, with a snippet around them", %{
    user: user,
    document: document
  } do
    History.append(document.id, state("Mélanger les œufs et le sucre"), "Mélanger")

    :ok = SearchIndex.sync()
    assert [found] = Search.search("oeuf sucres", user)
    assert found.id == document.id

    assert found.snippet == [
             text: "Mélanger les ",
             match: "œufs",
             text: " et le ",
             match: "sucre"
           ]
  end

  test "indexes at start what changed since it was indexed", %{user: user, document: document} do
    :ok = SearchIndex.sync()
    Padocs.SqliteRepo.delete_all(Padocs.Document.SearchDocument)

    assert search("tarte", user) == []
    assert {:ok, count} = Search.index_changed()
    assert count >= 1
    assert search("tarte", user) == [document.id]
  end

  test "excludes documents matching -word even with multiple OR terms", %{user: user} do
    cat_and_bird = Fixtures.create_document!(user, %{title: "Chat et oiseau"})
    dog_only = Fixtures.create_document!(user, %{title: "Chien fidèle"})
    :ok = SearchIndex.sync()

    found = search("chat chien -oiseau", user)
    assert dog_only.id in found
    refute cat_and_bird.id in found
  end

  test "deleting a document removes its sub-documents from search_documents too", %{
    user: user,
    document: parent
  } do
    {:ok, child} = Document.create_sub_document(parent.id, user)
    {:ok, _} = Document.rename_document(child, user, "Sous-document unique")
    :ok = SearchIndex.sync()

    assert Padocs.SqliteRepo.get_by(Padocs.Document.SearchDocument, document_id: child.id)

    :ok = Document.delete_document(parent.id)
    :ok = SearchIndex.sync()

    refute Padocs.SqliteRepo.get_by(Padocs.Document.SearchDocument, document_id: parent.id)
    refute Padocs.SqliteRepo.get_by(Padocs.Document.SearchDocument, document_id: child.id)
  end

  test "invalid tag_id returns no results instead of crashing", %{user: user} do
    :ok = SearchIndex.sync()
    assert Search.search("tarte", user, "not-a-uuid") == []
  end

  test "keeps remaining pending ids when a second batch fails after the first commits" do
    parent = self()
    fail_second = :atomics.new(1, [])
    :atomics.put(fail_second, 1, 1)

    index_fun = fn batch ->
      send(parent, {:batch, batch})

      if length(batch) == 1 and :atomics.get(fail_second, 1) == 1 do
        {:error, :busy}
      else
        :ok
      end
    end

    server =
      start_supervised!(
        {SearchIndex,
         name: nil, build: false, interval_ms: :timer.hours(1), index_fun: index_fun},
        id: :batched_search_index
      )

    ids = for i <- 1..101, do: "doc-#{i}"
    Enum.each(ids, &SearchIndex.changed(server, &1))

    capture_log(fn ->
      assert SearchIndex.sync(server) == :error
    end)

    assert_receive {:batch, first_batch}
    assert length(first_batch) == 100
    assert_receive {:batch, second_batch}
    assert second_batch == ["doc-101"]

    :atomics.put(fail_second, 1, 0)
    assert SearchIndex.sync(server) == :ok
    assert_receive {:batch, ["doc-101"]}
    refute_receive {:batch, _}
  end

  defp state(text) do
    doc = Yex.Doc.new()
    fragment = Yex.Doc.get_xml_fragment(doc, "document-store")

    Yex.XmlFragment.push(
      fragment,
      Yex.XmlElementPrelim.new("blockGroup", [
        Yex.XmlElementPrelim.new("blockContainer", [
          Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from(text)])
        ])
      ])
    )

    Yex.encode_state_as_update!(doc)
  end
end
