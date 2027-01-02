defmodule Padocs.FilesTest do
  use Padocs.DataCase

  alias Padocs.{Document, Files, Fixtures}
  alias Padocs.Files.StoredFile
  alias Padocs.SqliteRepo, as: Repo

  # A PNG without metadata, stored as uploaded.
  @png Fixtures.image("plain.png")

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Notes"})}
  end

  describe "upload" do
    test "the owner or an editor adds an image to a document", %{
      owner: owner,
      document: document
    } do
      editor = register_user()
      Fixtures.share!(owner, document, editor, :editor)

      for user <- [owner, editor] do
        assert {:ok, file} = Files.upload(user, document.id, @png)
        assert file.document_id == document.id
        assert file.content_type == "image/png"
        assert file.size == byte_size(@png)
        assert Files.read(file) == {:ok, @png}
      end
    end

    test "a viewer or a stranger cannot", %{owner: owner, document: document} do
      viewer = register_user()
      Fixtures.share!(owner, document, viewer, :viewer)

      for user <- [viewer, register_user()] do
        assert {:error, :forbidden} = Files.upload(user, document.id, @png)
        assert {:error, :forbidden} = Files.upload(user, document.id, "not an image")
      end

      assert {:error, :forbidden} = Files.upload(owner, "not-an-id", @png)
    end

    test "LocalStorage refuses path traversal keys" do
      for key <- ["../escape", "/etc/passwd", "files/../../escape"] do
        assert_raise ArgumentError, fn ->
          Padocs.Files.LocalStorage.read([root: System.tmp_dir!()], key)
        end
      end
    end

    test "only images, recognized by their bytes", %{owner: owner, document: document} do
      for data <- [
            "<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>",
            "just text",
            ""
          ] do
        assert {:error, :unsupported_type} = Files.upload(owner, document.id, data)
      end

      for {name, type} <- [
            {"photo.jpg", "image/jpeg"},
            {"plain.gif", "image/gif"},
            {"photo.webp", "image/webp"}
          ] do
        assert {:ok, %{content_type: ^type}} =
                 Files.upload(owner, document.id, Fixtures.image(name))
      end
    end

    test "an image whose structure cannot be read", %{owner: owner, document: document} do
      for data <- [
            <<0xFF, 0xD8, 0xFF, 0xE0, "jpeg">>,
            <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, "rest of the image">>,
            "RIFF" <> <<0::32>> <> "WEBPVP8 "
          ] do
        assert {:error, :unsupported_type} = Files.upload(owner, document.id, data)
      end
    end

    test "is stored without its metadata", %{owner: owner, document: document} do
      photo = Fixtures.image("photo.png")
      assert {:ok, file} = Files.upload(owner, document.id, photo)
      assert {:ok, stored} = Files.read(file)
      assert file.size == byte_size(stored)
      assert byte_size(stored) < byte_size(photo)
      refute stored =~ "SecretCam"
    end

    test "not beyond the largest size", %{owner: owner, document: document} do
      data = @png <> :binary.copy("x", Files.max_bytes())
      assert {:error, :too_large} = Files.upload(owner, document.id, data)
    end
  end

  describe "get_readable" do
    test "whoever can read the document reads its files", %{owner: owner, document: document} do
      viewer = register_user()
      Fixtures.share!(owner, document, viewer, :viewer)
      {:ok, file} = Files.upload(owner, document.id, @png)

      assert {:ok, _} = Files.get_readable(owner, file.id)
      assert {:ok, _} = Files.get_readable(viewer, file.id)
      assert {:error, :not_found} = Files.get_readable(register_user(), file.id)
      assert {:error, :not_found} = Files.get_readable(nil, file.id)
      assert {:error, :not_found} = Files.get_readable(owner, "nope")
    end

    test "anyone, while the document has a public link", %{owner: owner, document: document} do
      {:ok, file} = Files.upload(owner, document.id, @png)

      _token = Fixtures.read_link!(owner, document)
      assert {:ok, _} = Files.get_readable(nil, file.id)

      :ok = Document.disable_link(owner, document.id, :viewer)
      assert {:error, :not_found} = Files.get_readable(nil, file.id)
    end

    test "not by a link to write, but by its editors once joined", %{
      owner: owner,
      document: document
    } do
      {:ok, file} = Files.upload(owner, document.id, @png)
      token = Fixtures.write_link!(owner, document)
      editor = register_user()

      assert {:error, :not_found} = Files.get_readable(nil, file.id)
      assert {:error, :not_found} = Files.get_readable(editor, file.id)

      Fixtures.join_write_link!(editor, token)
      assert {:ok, _} = Files.get_readable(editor, file.id)

      # renewed: the editors through the old link lose the file
      _new = Fixtures.write_link!(owner, document)
      assert {:error, :not_found} = Files.get_readable(editor, file.id)
    end

    test "nobody but its owner, a file of a document in the trash", %{
      owner: owner,
      document: document
    } do
      viewer = register_user()
      Fixtures.share!(owner, document, viewer, :viewer)
      _token = Fixtures.read_link!(owner, document)
      {:ok, file} = Files.upload(owner, document.id, @png)

      :ok = Document.trash_document(owner, document.id)

      assert {:error, :not_found} = Files.get_readable(viewer, file.id)
      assert {:error, :not_found} = Files.get_readable(nil, file.id)
    end
  end

  describe "files of an import" do
    test "are their owner's only, until put into the document", %{owner: owner} do
      {:ok, file} = Files.upload(owner, nil, @png)
      assert file.document_id == nil

      assert {:ok, _} = Files.get_readable(owner, file.id)
      assert {:error, :not_found} = Files.get_readable(register_user(), file.id)
    end

    test "the import puts them into the new document", %{owner: owner} do
      {:ok, file} = Files.upload(owner, nil, @png)
      {:ok, other} = Files.upload(register_user(), nil, @png)

      {:ok, document} =
        Document.import_document(owner, "Rapport", Fixtures.yjs_state("Texte"), [
          file.id,
          other.id,
          "not-an-id"
        ])

      assert Files.list_ids([document.id]) == [file.id]
    end

    test "the import fails cleanly if one of its images was reserved for deletion", %{
      owner: owner
    } do
      {:ok, file} = Files.upload(owner, nil, @png)

      Repo.update_all(from(f in StoredFile, where: f.id == ^file.id),
        set: [deleting_at: DateTime.utc_now()]
      )

      assert {:error, :file_deleted} =
               Document.import_document(owner, "Rapport", Fixtures.yjs_state("Texte"), [file.id])
    end

    test "an import that failed deletes them, not those of others or of a document",
         %{owner: owner, document: document} do
      {:ok, file} = Files.upload(owner, nil, @png)
      stranger = register_user()
      {:ok, theirs} = Files.upload(stranger, nil, @png)
      {:ok, attached} = Files.upload(owner, document.id, @png)

      :ok = Files.discard(owner, [file.id, theirs.id, attached.id, "not-an-id", 42])

      assert {:error, :not_found} = Files.get_readable(owner, file.id)
      assert {:ok, _} = Files.get_readable(stranger, theirs.id)
      assert {:ok, _} = Files.get_readable(owner, attached.id)
    end

    test "those of imports never done are deleted after an hour, bytes included",
         %{owner: owner, document: document} do
      {:ok, old} = Files.upload(owner, nil, @png)
      {:ok, recent} = Files.upload(owner, nil, @png)
      {:ok, attached} = Files.upload(owner, document.id, @png)

      two_hours_ago = DateTime.add(DateTime.utc_now(), -2, :hour)

      Repo.update_all(from(f in StoredFile, where: f.id in ^[old.id, attached.id]),
        set: [inserted_at: two_hours_ago]
      )

      assert %{pending: 1} = Padocs.Files.Sweeper.sweep()

      assert {:error, :not_found} = Files.get_readable(owner, old.id)
      assert {:error, _} = Files.read(old)
      assert {:ok, _} = Files.get_readable(owner, recent.id)
      assert {:ok, _} = Files.get_readable(owner, attached.id)
    end

    test "a user holds a limited size of them at a time", %{owner: owner, document: document} do
      {:ok, file} = Files.upload(owner, nil, @png)

      Repo.update_all(from(f in StoredFile, where: f.id == ^file.id),
        set: [size: Files.max_pending_bytes()]
      )

      assert {:error, :too_many_pending} = Files.upload(owner, nil, @png)
      # not those of documents, nor others'
      assert {:ok, _} = Files.upload(owner, document.id, @png)
      assert {:ok, _} = Files.upload(register_user(), nil, @png)

      # until their import ends
      :ok = Files.attach(owner, [file.id], document.id)
      assert {:ok, _} = Files.upload(owner, nil, @png)
    end
  end

  test "deleting a document for good deletes its files and those of its sub-documents", %{
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    {:ok, file} = Files.upload(owner, document.id, @png)
    {:ok, child_file} = Files.upload(owner, child.id, @png)

    :ok = Document.trash_document(owner, document.id)
    :ok = Document.purge_document(owner, document.id)

    assert Files.list_ids([document.id, child.id]) == []

    for file <- [file, child_file] do
      assert {:error, :enoent} = Files.read(file)
    end
  end
end
