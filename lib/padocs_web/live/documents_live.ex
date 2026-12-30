defmodule PadocsWeb.DocumentsLive do
  @moduledoc """
  The list of the documents, at /documents: where signing in leads, and where
  the document's page goes back to ("Documents" at the start of its bar).

  Its body is the search (`PadocsWeb.SearchModal` as a page): the recent
  documents first, the user's own, those shared with them and the trash as
  filters, the tags, and the search through the titles and the text. A
  document is opened from it, created ("New document"), or imported (its
  menu, see `PadocsWeb.DocumentsLive.Import`).

  `?scope=own` (resp. `shared`, `trash`, `recent`) opens it on that filter;
  `?search=trash`, the address the messages about the trash give, too;
  `?tag=<id>`, on the documents carrying that tag (a tag of a document,
  clicked there).
  """
  use PadocsWeb, :live_view

  alias Padocs.Document
  alias PadocsWeb.DocumentsLive.Import

  @scopes ~w(recent own shared trash)
  @import_events Import.events()

  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      wide
      documents_page
      return_to={@return_to}
    >
      <div class="mb-5 flex flex-wrap items-end justify-between gap-3">
        <h1 id="documents-title" class="text-2xl font-semibold tracking-tight">
          {gettext("Documents")}
        </h1>
        <.new_document_menu />
      </div>
      <.live_component
        module={PadocsWeb.SearchModal}
        id="documents-search"
        layout={:page}
        user={@current_user}
        initial_scope={@scope}
        initial_tag={@tag}
      />
    </Layouts.app>
    """
  end

  # "New document", and beside it the menu of the imports: the DocumentImport
  # hook of each input keeps the whole busy (`data-import`) until done.
  defp new_document_menu(assigns) do
    ~H"""
    <div
      id="new-document-group"
      data-import
      class="group/import relative flex aria-busy:pointer-events-none"
      phx-click-away={hide_import_menu()}
    >
      <button
        id="documents-new"
        type="button"
        phx-click="new_document"
        class="btn btn-primary btn-sm rounded-r-none"
      >
        <.icon name="hero-plus-micro" class="size-4 group-aria-busy/import:hidden" />
        <span class="loading loading-spinner loading-xs hidden group-aria-busy/import:inline-block"></span>
        {gettext("New document")}
      </button>
      <button
        id="import-menu-button"
        type="button"
        aria-haspopup="true"
        aria-expanded="false"
        aria-controls="new-document-menu"
        aria-label={gettext("Import")}
        title={gettext("Import")}
        phx-click={toggle_import_menu()}
        class="btn btn-primary btn-sm rounded-l-none border-l-primary-content/30 px-2"
      >
        <.icon name="hero-chevron-down-micro" class="size-4" />
      </button>
      <ul
        id="new-document-menu"
        data-import-menu
        aria-labelledby="import-menu-button"
        phx-window-keydown={hide_import_menu()}
        phx-key="Escape"
        class="absolute top-[calc(100%+6px)] right-0 z-50 hidden w-64 rounded-[4px] border border-(--color-border-strong) bg-base-100 p-1 shadow-pop"
      >
        <li>
          <label
            id="import-document"
            class="flex cursor-pointer items-start gap-2.5 rounded-[3px] px-2.5 py-2 text-[13px] transition-colors hover:bg-base-200 focus-within:bg-base-200"
          >
            <.icon name="hero-arrow-up-tray" class="mt-0.5 size-4 shrink-0 text-base-content/75" />
            <span>
              {gettext("Import files…")}
              <span class="block font-mono text-[10.5px] text-base-content/65">
                {gettext("Markdown, HTML, text, Word or zip")}
              </span>
            </span>
            <input
              id="import-files"
              type="file"
              multiple
              accept=".md,.markdown,.txt,.html,.htm,.docx,.zip,application/zip,text/markdown,text/plain,text/html,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
              phx-hook="DocumentImport"
              class="sr-only"
            />
          </label>
        </li>
        <li>
          <label
            id="import-folder"
            class="flex cursor-pointer items-start gap-2.5 rounded-[3px] px-2.5 py-2 text-[13px] transition-colors hover:bg-base-200 focus-within:bg-base-200"
          >
            <.icon name="hero-folder" class="mt-0.5 size-4 shrink-0 text-base-content/75" />
            <span>
              {gettext("Import a folder…")}
              <span class="block font-mono text-[10.5px] text-base-content/65">
                {gettext("An Obsidian vault, a Logseq graph…")}
              </span>
            </span>
            <input
              id="import-folder-files"
              type="file"
              webkitdirectory
              phx-hook="DocumentImport"
              class="sr-only"
            />
          </label>
        </li>
      </ul>
    </div>
    """
  end

  defp toggle_import_menu do
    JS.toggle(
      to: "#new-document-menu",
      in:
        {"transition ease-out duration-100", "opacity-0 -translate-y-1",
         "opacity-100 translate-y-0"},
      out: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#import-menu-button")
  end

  defp hide_import_menu do
    JS.hide(
      to: "#new-document-menu",
      transition: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.set_attribute({"aria-expanded", "false"}, to: "#import-menu-button")
  end

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: gettext("Documents"), archive_plan: %{})}

  # The filter is read on the way in; the search keeps the one picked
  # afterwards, and tells it to be put in the address (:search_filters).
  def handle_params(params, uri, socket) do
    scope =
      case params do
        %{"scope" => scope} when scope in @scopes -> String.to_existing_atom(scope)
        %{"search" => "trash"} -> :trash
        _ -> nil
      end

    # Looked up among those the user can see, the id coming from the address
    tag =
      with %{"tag" => id} <- params do
        Enum.find(Document.visible_tags(socket.assigns.current_user), &(&1.id == id))
      else
        _ -> nil
      end

    # the preferences come back here, with the same filter
    %URI{path: path, query: query} = URI.parse(uri)
    return_to = if query, do: path <> "?" <> query, else: path

    {:noreply, assign(socket, scope: scope, tag: tag, return_to: return_to)}
  end

  # Empty, it is deleted when its page is left (see YPersistence).
  def handle_event("new_document", _params, socket) do
    {:ok, document} = Document.create_document(socket.assigns.current_user)
    {:noreply, push_navigate(socket, to: ~p"/documents/#{document.id}")}
  end

  def handle_event(event, params, socket) when event in @import_events,
    do: Import.handle_event(event, params, socket)

  # Restored from the trash (see SearchModal), whose message only the page
  # can show.
  def handle_info({:search_filters, scope, tag}, socket),
    do: {:noreply, push_patch(socket, to: documents_path(scope, tag), replace: true)}

  def handle_info({:document_restored, message}, socket),
    do: {:noreply, put_flash(socket, :info, message)}

  # The address of the list with `scope` and `tag`, read by handle_params/3
  defp documents_path(scope, tag) do
    params =
      case scope do
        nil -> []
        :trash -> [search: "trash"]
        scope -> [scope: scope]
      end ++ if(tag, do: [tag: tag.id], else: [])

    if params == [], do: ~p"/documents", else: ~p"/documents?#{params}"
  end
end
