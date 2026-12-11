defmodule PadocsWeb.DocumentLive.SidebarComponents do
  @moduledoc """
  Sidebar drawer, document list scopes, and sub-documents tree panel for
  `PadocsWeb.DocumentLive`, along with their colocated hooks (`.SubDocuments`
  and `.DocumentTree`).
  """
  use PadocsWeb, :html

  alias Padocs.Document.Policy

  attr :current_user, :map, required: true
  attr :document, :any, required: true
  attr :sidebar_scope, :atom, required: true
  attr :recent_ids, :list, required: true
  attr :scope_ids, :list, required: true
  attr :scope_more?, :boolean, required: true
  attr :documents, :map, required: true
  attr :trash, :list, required: true

  def sidebar_drawer(assigns) do
    ~H"""
    <div class="drawer-side z-20">
      <label for="sidebar-drawer" aria-label={gettext("Close the menu")} class="drawer-overlay"></label>
      <div
        id="sidebar"
        class={[
          "relative flex min-h-full w-64 flex-col border-r border-base-content/20 bg-base-100 p-4 lg:w-(--sidebar-width)",
          "lg:group-data-[ready]/drawer:transition-[margin-left,visibility] lg:duration-200 lg:ease-out",
          "lg:group-data-[resizing]/drawer:transition-none",
          "lg:group-data-[collapsed]/drawer:invisible lg:group-data-[collapsed]/drawer:-ml-(--sidebar-width)"
        ]}
      >
        <div class="mb-3 flex items-center justify-between">
          <Layouts.logo class="px-1" />
          <button
            id="search-button"
            type="button"
            phx-click="open_search"
            aria-label={gettext("Search")}
            aria-keyshortcuts="Control+K Meta+K"
            title={gettext("Search (Ctrl+K)")}
            class="btn btn-ghost btn-sm btn-square"
          >
            <.icon name="hero-magnifying-glass" class="size-5" />
          </button>
        </div>
        <%!-- "New document", and beside it the menu of the imports: files
             (Markdown, HTML, text, Word, zips) or a folder, two pickers,
             a browser's taking either files or a folder. Each file is
             converted in the browser and sent to the server (see the
             DocumentImport hook); meanwhile the whole is busy. --%>
        <div
          id="new-document-group"
          data-import
          class="group/import relative mb-3 flex aria-busy:pointer-events-none"
          phx-click-away={JS.hide(to: "#new-document-menu")}
        >
          <button
            id="new-document"
            class="btn btn-sm flex-1 justify-start rounded-r-none border-base-content bg-base-100 hover:bg-primary hover:text-primary-content"
            phx-click="new_document"
          >
            <.icon name="hero-plus" class="size-4" /> {gettext("New document")}
          </button>
          <button
            id="new-document-more"
            type="button"
            aria-haspopup="true"
            aria-controls="new-document-menu"
            aria-label={gettext("Import")}
            title={gettext("Import")}
            phx-click={JS.toggle(to: "#new-document-menu")}
            class="btn btn-sm btn-square -ml-0.5 rounded-l-none border-base-content bg-base-100 hover:bg-primary hover:text-primary-content"
          >
            <.icon
              name="hero-chevron-down-micro"
              class="size-4 group-aria-busy/import:hidden"
            />
            <span class="loading loading-spinner loading-xs hidden group-aria-busy/import:inline-block"></span>
          </button>
          <ul
            id="new-document-menu"
            data-import-menu
            phx-window-keydown={JS.hide(to: "#new-document-menu")}
            phx-key="Escape"
            class="absolute top-full right-0 left-0 z-20 mt-1 hidden border-2 border-base-content bg-base-100 py-1 shadow-hard"
          >
            <li>
              <label
                id="import-document"
                class="flex cursor-pointer items-start gap-2 px-3 py-1.5 text-sm hover:bg-base-200 focus-within:bg-base-200"
              >
                <.icon name="hero-document-text" class="mt-0.5 size-4 shrink-0" />
                <span>
                  {gettext("Import files…")}
                  <span class="block text-xs text-base-content/60">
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
                class="flex cursor-pointer items-start gap-2 px-3 py-1.5 text-sm hover:bg-base-200 focus-within:bg-base-200"
              >
                <.icon name="hero-folder" class="mt-0.5 size-4 shrink-0" />
                <span>
                  {gettext("Import a folder…")}
                  <span class="block text-xs text-base-content/60">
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
        <%!-- The documents of the scope picked above them: those the user
             opened last (the last first), their own, those shared with
             them (the last updated first), or their trash (the last
             deleted first), where they are restored --%>
        <nav
          id="sidebar-list"
          aria-labelledby="sidebar-scope-button"
          class="min-h-0 min-w-0 flex-1"
        >
          <div class="relative mb-2" phx-click-away={JS.hide(to: "#sidebar-scopes")}>
            <button
              id="sidebar-scope-button"
              type="button"
              aria-haspopup="true"
              aria-controls="sidebar-scopes"
              phx-click={JS.toggle(to: "#sidebar-scopes")}
              class="flex cursor-pointer items-center gap-1 px-1 text-xs uppercase text-base-content/70 transition-colors hover:text-base-content"
            >
              {scope_label(@sidebar_scope)}
              <.icon name="hero-chevron-down-micro" class="size-4" />
            </button>
            <ul
              id="sidebar-scopes"
              phx-window-keydown={JS.hide(to: "#sidebar-scopes")}
              phx-key="Escape"
              class="absolute top-full left-0 z-20 mt-1 hidden w-52 border-2 border-base-content bg-base-100 py-1 shadow-hard"
            >
              <li :for={{name, {label, icon, _empty}} <- PadocsWeb.SearchModal.scopes()}>
                <button
                  id={"sidebar-scope-#{name}"}
                  type="button"
                  phx-click={
                    JS.hide(to: "#sidebar-scopes")
                    |> JS.push("pick_sidebar_scope", value: %{scope: name})
                  }
                  aria-current={to_string(name == @sidebar_scope)}
                  class="flex w-full cursor-pointer items-center gap-2 px-3 py-1.5 text-left text-sm hover:bg-base-200 aria-[current=true]:font-medium"
                >
                  <.icon name={icon} class="size-4 shrink-0" /> {label}
                  <.icon
                    :if={name == @sidebar_scope}
                    name="hero-check-micro"
                    class="ml-auto size-4"
                  />
                </button>
              </li>
            </ul>
          </div>
          <ul id="sidebar-documents" class="menu w-full p-0">
            <li class="hidden px-1 py-1 text-xs text-base-content/60 only:block">
              {scope_empty_text(@sidebar_scope)}
            </li>
            <li
              :for={
                document <-
                  sidebar_documents(@sidebar_scope, @recent_ids, @scope_ids, @documents, @trash)
              }
              id={"sidebar-#{document.id}"}
              class="w-full min-w-0"
            >
              <.link
                :if={@sidebar_scope != :trash}
                patch={~p"/documents/#{document.id}"}
                class={[
                  "group flex w-full min-w-0 items-center gap-2 py-1 pl-1",
                  @document && @document.id == document.id && "menu-active"
                ]}
              >
                <.icon name="hero-document-text" class="size-4 shrink-0" />
                <span class="min-w-0 flex-1 truncate group-hover:whitespace-normal group-hover:[overflow-wrap:anywhere] group-focus-visible:whitespace-normal group-focus-visible:[overflow-wrap:anywhere]">
                  {document.title || gettext("Untitled")}
                </span>
              </.link>
              <div
                :if={@sidebar_scope == :trash}
                class="group flex w-full min-w-0 items-center gap-2 py-1 pr-1 pl-1 text-base-content/70 hover:bg-transparent"
              >
                <.icon name="hero-document-text" class="size-4 shrink-0" />
                <span class="min-w-0 flex-1 truncate group-hover:whitespace-normal group-hover:[overflow-wrap:anywhere]">
                  {document.title || gettext("Untitled")}
                </span>
                <button
                  id={"sidebar-restore-#{document.id}"}
                  type="button"
                  phx-click="restore_document"
                  phx-value-id={document.id}
                  title={gettext("Restore")}
                  aria-label={
                    gettext("Restore “%{title}”", title: document.title || gettext("Untitled"))
                  }
                  class="flex size-5 shrink-0 cursor-pointer items-center justify-center opacity-60 hover:opacity-100"
                >
                  <.icon name="hero-arrow-uturn-left-micro" class="size-4" />
                </button>
              </div>
            </li>
          </ul>
          <button
            :if={@scope_more? and @sidebar_scope in [:own, :shared]}
            id="sidebar-more"
            type="button"
            phx-click="more_sidebar_documents"
            class="mt-2 block cursor-pointer px-1 text-xs text-base-content/70 decoration-dotted underline-offset-2 transition-colors hover:text-base-content hover:underline"
          >
            {gettext("Show more")}
          </button>
          <%!-- Deleting for good is done in the search's trash --%>
          <.link
            :if={@sidebar_scope == :trash and @document}
            id="sidebar-open-trash"
            patch={~p"/documents/#{@document.id}?search=trash"}
            class="mt-2 block px-1 text-xs text-base-content/70 decoration-dotted underline-offset-2 hover:text-base-content hover:underline"
          >
            {gettext("Manage the trash")}
          </.link>
        </nav>
        <Layouts.account current_user={@current_user} />
      </div>
    </div>
    <%!-- Tabs floating on the menu's edge, at mid-height (large screens):
         one folds the menu, the other, on the screen's edge, unfolds it --%>
    <button
      id="sidebar-collapse"
      type="button"
      data-sidebar-toggle
      aria-controls="sidebar"
      aria-label={gettext("Fold the menu")}
      title={gettext("Fold the menu (Ctrl+\\)")}
      class={[
        "fixed top-1/2 left-[calc(var(--sidebar-width)-0.625rem)] z-40 hidden h-10 w-5 -translate-y-1/2",
        "cursor-pointer items-center justify-center border border-base-content/40 bg-base-100 text-base-content/70",
        "transition-colors hover:border-base-content hover:bg-base-200 hover:text-base-content",
        "focus-visible:border-base-content focus-visible:outline-none",
        "lg:flex lg:group-data-[collapsed]/drawer:hidden"
      ]}
    >
      <.icon name="hero-chevron-left-micro" class="size-4" />
    </button>
    <button
      id="sidebar-expand"
      type="button"
      data-sidebar-toggle
      aria-controls="sidebar"
      aria-label={gettext("Unfold the menu")}
      title={gettext("Unfold the menu (Ctrl+\\)")}
      class={[
        "fixed top-1/2 left-0 z-40 hidden h-10 w-5 -translate-y-1/2",
        "cursor-pointer items-center justify-center border border-l-0 border-base-content/40 bg-base-100 text-base-content/70",
        "transition-colors hover:border-base-content hover:bg-base-200 hover:text-base-content",
        "focus-visible:border-base-content focus-visible:outline-none",
        "lg:group-data-[collapsed]/drawer:flex"
      ]}
    >
      <.icon name="hero-chevron-right-micro" class="size-4" />
    </button>
    <%!-- Dragged, or moved with the arrows, to resize the menu; a double
         click gives it back its width. Fixed on the menu's edge, outside it
         (it clips what overflows): 6 px on the menu's side, where its strip
         shows, 8 px on the document's side, only widening the area to grab --%>
    <div
      id="sidebar-resize"
      data-sidebar-resize
      role="separator"
      aria-orientation="vertical"
      aria-controls="sidebar"
      aria-label={gettext("Width of the menu")}
      aria-valuemin="192"
      aria-valuemax="480"
      tabindex="0"
      title={gettext("Drag to resize, double-click for the default width")}
      class={[
        "group/handle fixed inset-y-0 left-[calc(var(--sidebar-width)-0.375rem)] z-30 hidden w-3.5",
        "cursor-col-resize touch-none focus-visible:outline-none lg:block lg:group-data-[collapsed]/drawer:hidden"
      ]}
    >
      <span class={[
        "absolute inset-y-0 left-0 w-1.5 transition-colors",
        "group-hover/handle:bg-base-content/30 group-focus-visible/handle:bg-base-content/50",
        "group-data-[resizing]/drawer:bg-base-content/50"
      ]}></span>
    </div>
    """
  end

  attr :document, :any, required: true
  attr :ancestors, :list, required: true
  attr :documents, :map, required: true
  attr :children, :map, required: true
  attr :loaded, :any, required: true
  attr :expanded, :any, required: true
  attr :user_id, :string, required: true
  attr :active_empty?, :boolean, required: true
  attr :deleting, :any, required: true
  attr :history_open?, :boolean, required: true

  # The tree of the open document, from its highest parent, shown on the page
  # from the breadcrumb's menus: a column beside the menu (on top of the page
  # on small screens), hidden while the history is open.
  def tree_panel(assigns) do
    ~H"""
    <aside
      id="tree-panel"
      phx-hook=".SubDocuments"
      aria-labelledby="tree-title"
      class={[
        "hidden flex-col border-b border-base-content/20 px-4 py-4",
        !@history_open? &&
          [
            "group-data-[tree-pinned]/drawer:order-first group-data-[tree-pinned]/drawer:flex",
            "lg:sticky lg:top-0 lg:h-dvh lg:w-64 lg:shrink-0 lg:overflow-y-auto lg:border-b-0 lg:pt-6"
          ]
      ]}
    >
      <h2 id="tree-title" class="mb-2 px-1 text-xs uppercase text-base-content/70">
        {gettext("Sub-documents")}
      </h2>
      <.document_tree
        document={@document}
        ancestors={@ancestors}
        documents={@documents}
        children={@children}
        loaded={@loaded}
        expanded={@expanded}
        user_id={@user_id}
        active_empty?={@active_empty?}
        deleting={@deleting}
      />
      <button
        id="tree-unpin"
        type="button"
        data-tree-pin
        class="mt-3 flex items-center gap-1.5 self-start px-1 text-xs text-base-content/70 hover:text-base-content hover:underline"
      >
        <.icon name="hero-arrow-right-start-on-rectangle-micro" class="size-4" />
        {gettext("Remove from the page")}
      </button>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".SubDocuments">
        // Shows the tree of sub-documents on the page, or not, from the
        // [data-tree-pin] buttons (the breadcrumb's menus, the column's
        // own), the choice being kept in this browser. The state is an
        // attribute of #app-drawer, set through this.js() so that
        // LiveView's patches keep it.
        const KEY = "padocs:sub-documents"

        export default {
          mounted() {
            this.drawer = document.getElementById("app-drawer")
            this.pinned = this.load()
            this.apply()
            this.onClick = e => {
              if (!e.target.closest("[data-tree-pin]")) return
              e.target.closest("[popover]")?.hidePopover()
              this.pinned = !this.pinned
              this.apply()
              this.save()
            }
            document.addEventListener("click", this.onClick)
          },
          destroyed() {
            document.removeEventListener("click", this.onClick)
          },
          apply() {
            if (this.pinned) this.js().setAttribute(this.drawer, "data-tree-pinned", "")
            else this.js().removeAttribute(this.drawer, "data-tree-pinned")
          },
          load() {
            try {
              return localStorage.getItem(KEY) === "pinned"
            } catch {
              return false
            }
          },
          save() {
            try {
              if (this.pinned) localStorage.setItem(KEY, "pinned")
              else localStorage.removeItem(KEY)
            } catch {}
          }
        }
      </script>
    </aside>
    """
  end

  attr :document, :any, required: true
  attr :ancestors, :list, required: true
  attr :documents, :map, required: true, doc: "the documents listed, by id"
  attr :children, :map, required: true, doc: "the sub-documents of each document's id"
  attr :loaded, :any, required: true, doc: "the ids of those whose sub-documents are listed"
  attr :expanded, :any, required: true
  attr :user_id, :string, required: true
  attr :active_empty?, :boolean, required: true
  attr :deleting, :any, required: true

  # The tree of the open document, from its highest parent, the others being
  # found by the search. They are dragged onto one another to move them (see
  # the DocumentTree hook).
  defp document_tree(assigns) do
    ~H"""
    <div id="documents-tree" phx-hook=".DocumentTree" class="group/tree">
      <ul id="documents" class="menu w-full p-0">
        <.document_items
          documents={tree_root(@document, @ancestors, @documents)}
          children={@children}
          loaded={@loaded}
          active_id={@document && @document.id}
          expanded={@expanded}
          user_id={@user_id}
          active_empty?={@active_empty?}
          deleting={@deleting}
        />
      </ul>
      <div
        id="documents-root-drop"
        data-drop-target="root"
        class="mt-1 hidden items-center justify-center gap-1.5 border-2 border-dashed border-base-content/40 px-3 py-2 text-xs text-base-content/70 transition-colors group-data-[dragging=root]/tree:flex data-[drop-over]:border-base-content data-[drop-over]:bg-base-200 data-[drop-over]:text-base-content"
      >
        <.icon name="hero-arrow-up-left-micro" class="size-4" /> {gettext("Move to the root")}
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".DocumentTree">
      // Drags a document of the sidebar: into another, before or after
      // another (the top, middle or bottom of its row), or onto the root's
      // zone; then asks the server to move it there. The rows tell what
      // they allow (see document_items/1). The attributes it sets go
      // through this.js(), so that LiveView's patches keep them.
      export default {
        mounted() {
          this.el.addEventListener("dragstart", e => {
            const row = e.target.closest?.("[data-document-row][draggable=true]")
            if (!row) return
            this.dragged = row
            e.dataTransfer.effectAllowed = "move"
            e.dataTransfer.setData("text/plain", row.dataset.documentId)
            const toRoot = this.canMove() && "canRoot" in row.dataset && row.dataset.parentId
            this.js().setAttribute(this.el, "data-dragging", toRoot ? "root" : "")
            this.js().setAttribute(row, "data-dragged", "")
          })
          this.el.addEventListener("dragover", e => {
            const target = this.target(e)
            this.over(target)
            if (!target) return
            e.preventDefault()
            e.dataTransfer.dropEffect = "move"
          })
          this.el.addEventListener("dragleave", e => {
            if (!this.el.contains(e.relatedTarget)) this.over(null)
          })
          this.el.addEventListener("drop", e => {
            const target = this.target(e)
            if (!target) return
            e.preventDefault()
            const id = this.dragged.dataset.documentId
            if (target.place === "root")
              this.pushEvent("move_document", {id, parent_id: null})
            else if (target.place === "into")
              this.pushEvent("move_document", {id, parent_id: target.el.dataset.documentId})
            else
              this.pushEvent("place_document", {
                id,
                sibling_id: target.el.dataset.documentId,
                place: target.place
              })
            this.end()
          })
          this.el.addEventListener("dragend", () => this.end())
        },
        // Its owner can move it under another parent; whoever can write its
        // parent can order it there.
        canMove() {
          return "canMove" in this.dragged.dataset
        },
        // Where the dragged document may go, under the pointer, as `{el,
        // place}`: before or after a document whose parent its user can
        // write (to order it among its siblings, or move it there); into a
        // document they can write; or the root. Never itself nor one of its
        // descendants.
        target(e) {
          if (!this.dragged) return null
          const zone = e.target.closest?.('[data-drop-target="root"]')
          if (zone)
            return this.el.dataset.dragging === "root" ? {el: zone, place: "root"} : null
          const row = e.target.closest?.("[data-document-row]")
          if (!row || this.dragged.closest("li").contains(row)) return null

          const sameParent = row.dataset.parentId === this.dragged.dataset.parentId
          const inOrder =
            "inOrder" in row.dataset &&
            (sameParent ? "inOrder" in this.dragged.dataset : this.canMove())
          const into =
            row.dataset.dropTarget === "document" &&
            this.canMove() &&
            row.dataset.documentId !== this.dragged.dataset.parentId

          const rect = row.getBoundingClientRect()
          const y = (e.clientY - rect.top) / rect.height
          const edge = into ? 0.25 : 0.5
          if (inOrder && y < edge) return {el: row, place: "before"}
          if (inOrder && y > 1 - edge) return {el: row, place: "after"}
          return into ? {el: row, place: "into"} : null
        },
        // Highlights `target`; a folded document held under the pointer, to
        // drop into, unfolds, to drop among its sub-documents.
        over(target) {
          const same =
            target && this.current && target.el === this.current.el && target.place === this.current.place
          if (same || (!target && !this.current)) return
          if (this.current) this.js().removeAttribute(this.current.el, "data-drop-over")
          clearTimeout(this.unfold)
          this.current = target
          if (!target) return
          this.js().setAttribute(target.el, "data-drop-over", target.place)
          if (target.place === "into" && "folded" in target.el.dataset) {
            const id = target.el.dataset.documentId
            this.unfold = setTimeout(() => this.pushEvent("toggle_document", {id}), 700)
          }
        },
        end() {
          this.over(null)
          if (this.dragged) this.js().removeAttribute(this.dragged, "data-dragged")
          this.dragged = null
          this.js().removeAttribute(this.el, "data-dragging")
        },
        destroyed() {
          clearTimeout(this.unfold)
        }
      }
    </script>
    """
  end

  attr :documents, :list, required: true
  attr :children, :map, required: true, doc: "the sub-documents of each document's id"

  attr :loaded, :any,
    required: true,
    doc: "the ids of the documents whose sub-documents are listed"

  attr :active_id, :string, required: true
  attr :expanded, :any, required: true, doc: "the ids of the documents unfolded"
  attr :user_id, :string, required: true
  attr :active_empty?, :boolean, required: true, doc: "whether the open document's body is empty"
  attr :deleting, :any, required: true, doc: "the ids of the empty documents left, being deleted"

  attr :parent_writable?, :boolean,
    default: false,
    doc: "whether the user can write the parent of these documents, to order them"

  defp document_items(assigns) do
    # those with sub-documents: listed, or not listed yet
    foldable =
      for document <- assigns.documents,
          assigns.children[document.id] ||
            (document.has_children && !MapSet.member?(assigns.loaded, document.id)),
          into: MapSet.new(),
          do: document.id

    assigns = assign(assigns, foldable: foldable)

    ~H"""
    <li :for={document <- @documents} id={"documents-#{document.id}"}>
      <div
        data-document-row
        data-document-id={document.id}
        data-parent-id={document.parent_id}
        data-can-root={document.owner_id == @user_id}
        data-drop-target={Policy.can?(document.role, :write) && "document"}
        data-can-move={Policy.can?(document.role, :share)}
        data-in-order={@parent_writable?}
        data-folded={
          MapSet.member?(@foldable, document.id) && !MapSet.member?(@expanded, document.id)
        }
        draggable={to_string(Policy.can?(document.role, :share) or @parent_writable?)}
        class={[
          "group gap-1 py-1 pr-1 pl-1 transition-[opacity,box-shadow] duration-150",
          "data-[drop-over=into]:bg-base-200 data-[drop-over=into]:ring-2 data-[drop-over=into]:ring-base-content data-[drop-over=into]:ring-inset",
          "data-[drop-over=before]:shadow-[inset_0_2px_0_0_var(--color-base-content)]",
          "data-[drop-over=after]:shadow-[inset_0_-2px_0_0_var(--color-base-content)]",
          "data-[dragged]:opacity-40",
          @active_id == document.id && "menu-active"
        ]}
      >
        <button
          :if={MapSet.member?(@foldable, document.id)}
          id={"documents-#{document.id}-toggle"}
          type="button"
          phx-click="toggle_document"
          phx-value-id={document.id}
          aria-expanded={to_string(MapSet.member?(@expanded, document.id))}
          aria-label={
            gettext("Sub-documents of “%{title}”", title: document.title || gettext("Untitled"))
          }
          class="flex size-5 shrink-0 cursor-pointer items-center justify-center opacity-60 hover:opacity-100"
        >
          <.icon
            name="hero-chevron-right-micro"
            class={[
              "size-4 transition-transform duration-150",
              MapSet.member?(@expanded, document.id) && "rotate-90"
            ]}
          />
        </button>
        <span :if={!MapSet.member?(@foldable, document.id)} class="size-5 shrink-0"></span>
        <.link
          patch={~p"/documents/#{document.id}"}
          draggable="false"
          class="flex min-w-0 flex-1 items-center gap-2"
        >
          <.icon name="hero-document-text" class="size-4 shrink-0" />
          <%!-- The whole title while pointed at or focused --%>
          <span class="truncate group-hover:whitespace-normal group-hover:[overflow-wrap:anywhere] group-has-focus-visible:whitespace-normal group-has-focus-visible:[overflow-wrap:anywhere]">
            {document.title || gettext("Untitled")}
          </span>
        </.link>
        <.deletion_mark
          :if={MapSet.member?(@deleting, document.id)}
          id={"documents-#{document.id}-deleting"}
          countdown
        />
        <.deletion_mark
          :if={
            @active_id == document.id and @active_empty? and blank?(document.title) and
              !@children[document.id]
          }
          id={"documents-#{document.id}-empty"}
        />
        <button
          :if={Policy.can?(document.role, :write)}
          id={"documents-#{document.id}-new"}
          type="button"
          phx-click="new_sub_document"
          phx-value-id={document.id}
          title={gettext("New sub-document")}
          aria-label={
            gettext("New sub-document of “%{title}”", title: document.title || gettext("Untitled"))
          }
          class="flex size-5 shrink-0 cursor-pointer items-center justify-center opacity-0 transition-opacity group-hover:opacity-60 hover:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-60"
        >
          <.icon name="hero-plus-micro" class="size-4" />
        </button>
      </div>
      <ul :if={@children[document.id] && MapSet.member?(@expanded, document.id)}>
        <.document_items
          documents={@children[document.id]}
          children={@children}
          loaded={@loaded}
          active_id={@active_id}
          expanded={@expanded}
          user_id={@user_id}
          active_empty?={@active_empty?}
          deleting={@deleting}
          parent_writable?={Policy.can?(document.role, :write)}
        />
      </ul>
    </li>
    """
  end

  attr :id, :string, required: true
  attr :countdown, :boolean, default: false, doc: "whether the document was left, being deleted"

  # An empty document, deleted for good when left (see YPersistence), not put
  # in the trash: a cross in a dotted ring while open; once left, in a ring
  # emptying over the seconds before its deletion.
  defp deletion_mark(assigns) do
    assigns =
      assign(
        assigns,
        :label,
        if(assigns.countdown,
          do: gettext("Empty: being deleted"),
          else: gettext("Empty: deleted when you leave it")
        )
      )

    ~H"""
    <span
      id={@id}
      role="img"
      aria-label={@label}
      title={@label}
      class={[
        "relative flex size-5 shrink-0 items-center justify-center",
        if(@countdown, do: "text-error", else: "text-base-content/60")
      ]}
    >
      <svg viewBox="0 0 20 20" class="absolute inset-0 size-5 -rotate-90" aria-hidden="true">
        <circle
          cx="10"
          cy="10"
          r="8.5"
          fill="none"
          stroke="currentColor"
          stroke-width="1.5"
          class={
            if(@countdown,
              do: "[stroke-dasharray:53.41] motion-safe:animate-countdown",
              else: "[stroke-dasharray:2_2.45]"
            )
          }
        />
      </svg>
      <.icon name="hero-x-mark-micro" class="size-3" />
    </span>
    """
  end

  @doc "The sub-documents of each document, in their order (see `Padocs.Document.place_document/4`)."
  def children(documents) do
    documents
    |> Map.values()
    |> Enum.filter(&(&1.parent_id && Map.has_key?(documents, &1.parent_id)))
    |> Enum.sort_by(
      &{&1.position || 2_147_483_647, DateTime.to_unix(&1.inserted_at, :microsecond)}
    )
    |> Enum.group_by(& &1.parent_id)
  end

  defp sidebar_documents(:recent, recent_ids, _scope_ids, documents, _trash),
    do: for(id <- recent_ids, document = documents[id], do: document)

  defp sidebar_documents(:trash, _recent_ids, _scope_ids, _documents, trash), do: trash

  defp sidebar_documents(_scope, _recent_ids, scope_ids, documents, _trash) do
    for(id <- scope_ids, document = documents[id], do: document)
    |> Enum.sort_by(& &1.updated_at, {:desc, DateTime})
  end

  defp scope_label(scope), do: PadocsWeb.SearchModal.scopes() |> Keyword.fetch!(scope) |> elem(0)

  defp scope_empty_text(scope),
    do: PadocsWeb.SearchModal.scopes() |> Keyword.fetch!(scope) |> elem(2)

  # The first level of the sidebar: the highest of the open document's
  # ancestors, so that it shows in their whole tree; itself without any. Only
  # those linked to it without a gap: a parent the user cannot read would
  # leave it out of the tree.
  defp tree_root(nil, _ancestors, _documents), do: []

  defp tree_root(document, ancestors, documents) do
    root =
      ancestors
      |> Enum.reverse()
      |> Enum.reduce_while(document, fn ancestor, child ->
        if ancestor.id == child.parent_id, do: {:cont, ancestor}, else: {:halt, child}
      end)

    [Map.get(documents, root.id, root)]
  end

  defp blank?(title), do: is_nil(title) or String.trim(title) == ""
end
