defmodule PadocsWeb.DocumentsLive.Import do
  @moduledoc """
  The imports of the list of the documents (`PadocsWeb.DocumentsLive`): the
  events of the `DocumentImport` hook, which converts the files in the
  browser (Markdown, HTML, text, Word, zip archives, a folder) and sends each
  document's Yjs state. A file, an archive or a folder imported alone opens
  (an archive or a folder, at its root), once the hook is done with the whole
  choice ("open_imported"): leaving the page sooner would cut the imports
  still running.

  The archive being imported is kept in the `archive_plan` assign: the id
  and the parent's of each of its documents not created yet, by key (see
  "import_archive_plan").
  """
  use PadocsWeb, :html

  import Phoenix.LiveView, only: [put_flash: 3, push_navigate: 2]

  alias Padocs.Document
  alias Padocs.Document.Archive
  alias Padocs.Files

  # The entries of an archive read at most, beyond its documents and images
  @max_archive_entries 20_000

  @events ~w(import_document import_archive_plan import_archive_document import_archive_done import_failed open_imported)

  @doc "The events handled here."
  def events, do: @events

  # A file converted by the DocumentImport hook: its Yjs state, in base64.
  def handle_event("import_document", %{"name" => name, "state" => state} = params, socket)
      when is_binary(name) and is_binary(state) do
    title = name |> Path.rootname() |> String.trim()

    with {:ok, snapshot} <- Base.decode64(state),
         {:ok, document} <-
           Document.import_document(
             socket.assigns.current_user,
             title,
             snapshot,
             List.wrap(params["file_ids"])
           ) do
      {:reply, %{id: document.id},
       socket
       |> put_flash(
         :info,
         Enum.join(
           [imported_message(title, params["missing_images"]) | copied_images_message(params)],
           ", "
         )
       )}
    else
      _ ->
        # its images, uploaded beforehand, are of no use
        Files.discard(socket.assigns.current_user, List.wrap(params["file_ids"]))

        {:reply, %{},
         put_flash(socket, :error, gettext("“%{name}” could not be imported", name: name))}
    end
  end

  # An archive read by the DocumentImport hook: the plan of its import (see
  # Padocs.Document.Archive), from the paths of its entries. Each document
  # gets its id now, for the links between them, written before they are
  # created; the plan is kept, the hook then naming a document by its key.
  def handle_event("import_archive_plan", %{"name" => name, "paths" => paths}, socket)
      when is_binary(name) and is_list(paths) do
    plan =
      paths |> Enum.filter(&is_binary/1) |> Enum.take(@max_archive_entries) |> Archive.plan(name)

    documents = for document <- plan.documents, do: Map.put(document, :id, Ecto.UUID.generate())
    ids = Map.new(documents, &{&1.key, &1.id})

    planned =
      Map.new(documents, fn document ->
        {document.key, %{id: document.id, parent_id: ids[document.parent]}}
      end)

    {:reply,
     %{
       documents: documents,
       attachments: plan.attachments,
       skipped:
         for(
           %{path: path, reason: reason} <- plan.skipped,
           do: %{path: path, reason: to_string(reason)}
         )
     }, assign(socket, :archive_plan, planned)}
  end

  # A document of the plan, by its key, converted by the hook, or a folder
  # without content: created once, with the id and under the parent the plan
  # gave. Its front matter may give its title and tags.
  def handle_event("import_archive_document", %{"key" => key, "title" => title} = params, socket)
      when is_binary(title) do
    meta = Archive.front_matter(params["front_matter"])
    {planned, plan} = Map.pop(Map.get(socket.assigns, :archive_plan, %{}), key)
    socket = assign(socket, :archive_plan, plan)

    with %{id: id, parent_id: parent_id} <- planned,
         {:ok, snapshot} <- archive_state(params["state"]),
         {:ok, document} <-
           Document.import_document(
             socket.assigns.current_user,
             meta.title || String.trim(title),
             snapshot,
             List.wrap(params["file_ids"]),
             id: id,
             parent_id: parent_id,
             tags: meta.tags
           ) do
      {:reply, %{id: document.id}, socket}
    else
      _ ->
        Files.discard(socket.assigns.current_user, List.wrap(params["file_ids"]))
        {:reply, %{}, socket}
    end
  end

  # The archive imported: what was, and the root opened.
  def handle_event("import_archive_done", %{"name" => name} = params, socket) do
    socket = assign(socket, :archive_plan, %{})
    imported = integer(params["imported"])
    left_out = integer(params["left_out"])

    message =
      [
        ngettext(
          "“%{name}”: %{count} document imported",
          "“%{name}”: %{count} documents imported",
          imported,
          name: name
        ),
        left_out > 0 &&
          ngettext("%{count} file left out", "%{count} files left out", left_out)
        | copied_images_message(params)
      ]
      |> Enum.filter(& &1)
      |> Enum.join(", ")

    socket = put_flash(socket, if(imported > 0, do: :info, else: :error), message)

    # its root, for the hook to open once the whole choice is imported
    case params["root_id"] &&
           Document.get_document(socket.assigns.current_user, params["root_id"]) do
      {:ok, root} -> {:reply, %{root_id: root.id}, socket}
      _ -> {:reply, %{}, socket}
    end
  end

  # The document imported alone, opened when all is done (see the hook).
  # LiveView only carries to the next page the flash put in this very event:
  # the report of the import, put before, is put again.
  def handle_event("open_imported", %{"id" => id}, socket) do
    case Document.get_document(socket.assigns.current_user, id) do
      {:ok, document} ->
        socket =
          Enum.reduce(socket.assigns.flash, socket, fn {kind, message}, socket ->
            put_flash(socket, kind, message)
          end)

        {:noreply, push_navigate(socket, to: ~p"/documents/#{document.id}")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("import_failed", %{"name" => name, "reason" => reason} = params, socket) do
    message =
      case reason do
        "too_large" ->
          gettext("“%{name}” is too large (%{max} MB at most)",
            name: name,
            max: megabytes(params["max_bytes"])
          )

        _ ->
          gettext("“%{name}” could not be read", name: name)
      end

    {:reply, %{}, put_flash(socket, :error, message)}
  end

  # The state of a document of an archive, or an empty one for a folder.
  defp archive_state(nil), do: {:ok, Yex.encode_state_as_update!(Yex.Doc.new())}
  defp archive_state(state) when is_binary(state), do: Base.decode64(state)
  defp archive_state(_state), do: :error

  defp integer(value) when is_integer(value) and value >= 0, do: value
  defp integer(_value), do: 0

  # The images of a Word file the server refused (see convert.ts).
  defp imported_message(title, missing) when is_integer(missing) and missing > 0,
    do:
      ngettext(
        "“%{title}” imported, without its image",
        "“%{title}” imported, without its %{count} images",
        missing,
        title: title
      )

  defp imported_message(title, _missing), do: gettext("“%{title}” imported", title: title)

  # What became of the images an import linked on other sites: copied by the
  # server, or left as links.
  defp copied_images_message(params) do
    copied = integer(params["copied_images"])
    uncopied = integer(params["uncopied_images"])

    [
      copied > 0 &&
        ngettext("%{count} external image copied", "%{count} external images copied", copied),
      uncopied > 0 &&
        ngettext(
          "%{count} external image not reachable, left as a link",
          "%{count} external images not reachable, left as links",
          uncopied
        )
    ]
    |> Enum.filter(& &1)
  end

  defp megabytes(bytes) when is_integer(bytes) and bytes > 0, do: div(bytes, 1_000_000)
  defp megabytes(_bytes), do: 2
end
