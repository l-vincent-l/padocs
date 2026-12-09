defmodule Padocs.Files.UnusedTest do
  use Padocs.DataCase

  alias Padocs.{Files, Fixtures}
  alias Padocs.Document.{Document, History}
  alias Padocs.Files.StoredFile
  alias Padocs.SqliteRepo, as: Repo

  @png Fixtures.image("plain.png")

  # A document edited as the DocServer would: each step an update of its
  # own, appended to its log.
  defp editor do
    doc = Yex.Doc.new()
    %{doc: doc, fragment: Yex.Doc.get_xml_fragment(doc, "document-store")}
  end

  defp step(%{doc: doc}, document_id, fun) do
    before = Yex.encode_state_vector!(doc)
    fun.()
    append_update(document_id, Yex.encode_state_as_update!(doc, before))
  end

  defp append_update(document_id, data) do
    now = DateTime.utc_now()
    History.append_update(document_id, data, now, now)
  end

  defp insert_image(%{fragment: fragment} = editor, document_id, file) do
    step(editor, document_id, fn ->
      Yex.XmlFragment.push(fragment, Yex.XmlElementPrelim.empty("image"))
      {:ok, image} = Yex.XmlFragment.fetch(fragment, Yex.XmlFragment.length(fragment) - 1)
      Yex.XmlElement.insert_attribute(image, "url", Files.url(file.id))
    end)
  end

  defp remove_first(%{fragment: fragment} = editor, document_id) do
    step(editor, document_id, fn -> Yex.XmlFragment.delete(fragment, 0, 1) end)
  end

  # Merges every update of the document into one, as `History.thin/2` does
  # with those of the same range of time.
  defp merge_history(document_id) do
    updates = Repo.all(from u in Padocs.Document.Update, where: u.document_id == ^document_id)
    {:ok, merged} = updates |> Enum.sort_by(& &1.id) |> Enum.map(& &1.data) |> Yex.merge_updates()
    last = List.last(Enum.sort_by(updates, & &1.id))

    Repo.update_all(from(u in Padocs.Document.Update, where: u.id == ^last.id),
      set: [data: merged]
    )

    Repo.delete_all(
      from u in Padocs.Document.Update, where: u.id in ^(Enum.map(updates, & &1.id) -- [last.id])
    )
  end

  defp upload(owner, document), do: elem(Files.upload(owner, document.id, @png), 1)

  defp exists?(file), do: Repo.get(StoredFile, file.id) != nil

  setup do
    owner = Fixtures.confirmed_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Notes"})}
  end

  describe "delete_unused" do
    test "keeps an image shown, deletes one never shown", %{owner: owner, document: document} do
      shown = upload(owner, document)
      never = upload(owner, document)
      editor = editor()
      insert_image(editor, document.id, shown)

      assert Files.delete_unused(document.id) == 1
      assert exists?(shown)
      refute exists?(never)
      assert {:error, _} = Files.read(never)
      assert {:ok, _} = Files.read(shown)
    end

    test "keeps an image removed that a version still shows", %{owner: owner, document: document} do
      file = upload(owner, document)
      editor = editor()
      insert_image(editor, document.id, file)
      remove_first(editor, document.id)

      assert Files.delete_unused(document.id) == 0
      assert exists?(file)
    end

    test "deletes it once no version shows it any more", %{owner: owner, document: document} do
      file = upload(owner, document)
      editor = editor()
      insert_image(editor, document.id, file)
      remove_first(editor, document.id)
      # inserted and removed within one range of time: one point of history
      merge_history(document.id)

      assert Files.delete_unused(document.id) == 1
      refute exists?(file)
    end

    test "keeps it while another document mentions it", %{owner: owner, document: document} do
      file = upload(owner, document)
      other = Fixtures.create_document!(owner, %{title: "Other"})
      # copied there, then removed there too: its log still has it
      other_editor = editor()
      insert_image(other_editor, other.id, file)
      remove_first(other_editor, other.id)

      assert Files.delete_unused(document.id) == 0
      assert exists?(file)
    end

    test "reads the snapshot of a document without updates", %{owner: owner, document: document} do
      file = upload(owner, document)
      # its content written elsewhere, then given as its snapshot
      %{doc: doc} = editor = editor()
      other = Fixtures.create_document!(owner, %{title: "Scratch"})
      insert_image(editor, other.id, file)
      Repo.delete_all(from u in Padocs.Document.Update, where: u.document_id == ^other.id)

      Repo.update_all(from(d in Document, where: d.id == ^document.id),
        set: [snapshot: Yex.encode_state_as_update!(doc)]
      )

      assert Files.delete_unused(document.id) == 0
      assert exists?(file)
    end

    test "finds a link to a file in the text", %{owner: owner, document: document} do
      file = upload(owner, document)
      append_update(document.id, Fixtures.yjs_state("see #{Files.url(file.id)}"))

      assert Files.delete_unused(document.id) == 0
    end
  end

  describe "delete_unused_files" do
    setup %{owner: owner, document: document} do
      file = upload(owner, document)
      day_ago = DateTime.add(DateTime.utc_now(), -25, :hour)

      Repo.update_all(from(d in Document, where: d.id == ^document.id),
        set: [updated_at: day_ago]
      )

      %{image: file, before: DateTime.add(DateTime.utc_now(), -24, :hour)}
    end

    test "checks the documents left a day, once until they change",
         %{owner: owner, document: document, image: file, before: before} do
      assert Files.delete_unused_files(before) == 1
      refute exists?(file)

      second = upload(owner, document)
      # not changed since: not checked again
      assert Files.delete_unused_files(before) == 0
      assert exists?(second)

      # checked two days ago, changed since, and left a day again
      Repo.update_all(from(d in Document, where: d.id == ^document.id),
        set: [
          files_checked_at: DateTime.add(DateTime.utc_now(), -48, :hour),
          updated_at: DateTime.add(DateTime.utc_now(), -23, :hour)
        ]
      )

      assert Files.delete_unused_files(DateTime.add(DateTime.utc_now(), -22, :hour)) == 1
      refute exists?(second)
    end

    test "not a document edited within the day", %{document: document, image: file} do
      Repo.update_all(from(d in Document, where: d.id == ^document.id),
        set: [updated_at: DateTime.utc_now()]
      )

      assert Files.delete_unused_files(DateTime.add(DateTime.utc_now(), -24, :hour)) == 0
      assert exists?(file)
    end

    test "by the sweeper", %{image: file} do
      assert %{unused: 1} = Files.Sweeper.sweep()
      refute exists?(file)
    end
  end
end
