defmodule PadocsWeb.DocumentLive.SidebarComponents do
  @moduledoc """
  Unified micro-rail, sidebar drawer, document list scopes, and embedded
  sub-documents tree view for `PadocsWeb.DocumentLive`, along with the
  `.DocumentTree` colocated drag-and-drop hook.
  """
  use PadocsWeb, :html

  alias Padocs.Document.Policy

  attr :current_user, :map, required: true
  attr :document, :any, required: true
  attr :ancestors, :list, required: true
  attr :sidebar_scope, :atom, required: true
  attr :recent_ids, :list, required: true
  attr :scope_ids, :list, required: true
  attr :scope_more?, :boolean, required: true
  attr :documents, :map, required: true
  attr :children, :map, required: true
  attr :loaded, :any, required: true
  attr :expanded, :any, required: true
  attr :active_empty?, :boolean, required: true
  attr :deleting, :any, required: true
  attr :trash, :list, required: true
  attr :can_edit?, :boolean, required: true

  def sidebar_drawer(assigns) do
    has_tree? =
      assigns.document != nil and
        (assigns.ancestors != [] or Map.has_key?(assigns.children, assigns.document.id) or
           assigns.document.has_children == true)

    assigns = assign(assigns, :has_tree?, has_tree?)

    ~H"""
    <div class="drawer-side z-30 lg:!overflow-visible">
      <label for="sidebar-drawer" aria-label={gettext("Close the menu")} class="drawer-overlay"></label>
      <div id="nav-shell" class="relative flex h-dvh">
        <%!-- 1. Left micro-rail: brand, + create/import menu, global search,
             tree view, 4 global scopes, and account preferences --%>
        <nav
          id="icon-rail"
          aria-label={gettext("Navigation")}
          class="relative z-20 flex h-full w-12 shrink-0 flex-col items-center gap-1.5 border-r border-(--color-border) bg-(--color-rail) py-2.5"
        >
          <.link
            id="documents-link"
            navigate={~p"/documents"}
            aria-label="Padocs"
            title="Padocs"
            class="relative mb-2 flex size-[30px] items-center justify-center rounded-[3px] bg-(--color-brand-bg) font-pixel text-sm uppercase text-(--color-brand-fg) no-underline transition-opacity hover:opacity-90"
          >
            <span aria-hidden="true">P</span>
            <span
              class="absolute top-1 right-1 size-[5px] rounded-full bg-(--color-brand-dot)"
              aria-hidden="true"
            ></span>
          </.link>

          <%!-- "+" button opening the create & import popover --%>
          <div
            id="new-document-group"
            data-import
            class="group/import relative flex justify-center aria-busy:pointer-events-none"
            phx-click-away={hide_new_menu()}
          >
            <button
              id="new-document-more"
              type="button"
              aria-haspopup="true"
              aria-expanded="false"
              aria-controls="new-document-menu"
              aria-label={gettext("New or import")}
              title={gettext("New or import")}
              phx-click={toggle_new_menu()}
              class={[
                "flex size-[34px] cursor-pointer items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-base-100 text-base-content shadow-xs transition-colors",
                "hover:border-primary hover:bg-primary hover:text-primary-content",
                "aria-expanded:border-primary aria-expanded:bg-primary aria-expanded:text-primary-content"
              ]}
            >
              <.icon name="hero-plus" class="size-4 group-aria-busy/import:hidden" />
              <span class="loading loading-spinner loading-xs hidden group-aria-busy/import:inline-block"></span>
            </button>

            <ul
              id="new-document-menu"
              data-import-menu
              aria-labelledby="new-document-more"
              phx-window-keydown={hide_new_menu()}
              phx-key="Escape"
              class="absolute top-0 left-[calc(100%+10px)] z-50 hidden w-60 rounded-[4px] border border-(--color-border-strong) bg-base-100 p-1 shadow-pop"
            >
              <li>
                <button
                  id="new-document"
                  type="button"
                  data-drawer-close
                  phx-click={hide_new_menu() |> JS.push("new_document")}
                  class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-2 text-left text-[13px] transition-colors hover:bg-base-200"
                >
                  <.icon name="hero-document-plus" class="size-4 shrink-0 text-base-content/75" />
                  <span>{gettext("New document")}</span>
                </button>
              </li>
              <li :if={@document && @can_edit?}>
                <button
                  id="new-sub-document"
                  type="button"
                  data-drawer-close
                  phx-click={
                    hide_new_menu()
                    |> JS.push("new_sub_document", value: %{id: @document.id})
                  }
                  class="flex w-full cursor-pointer items-start gap-2.5 rounded-[3px] px-2.5 py-2 text-left text-[13px] transition-colors hover:bg-base-200"
                >
                  <.icon
                    name="hero-bars-3-bottom-left"
                    class="mt-0.5 size-4 shrink-0 text-base-content/75"
                  />
                  <span class="min-w-0">
                    <span class="block">{gettext("New sub-document")}</span>
                    <span class="block truncate font-mono text-[10.5px] text-base-content/65">
                      {gettext("Under “%{title}”", title: @document.title || gettext("Untitled"))}
                    </span>
                  </span>
                </button>
              </li>
              <li class="my-1 h-px bg-(--color-border)" aria-hidden="true"></li>
              <li>
                <label
                  id="import-document"
                  class="flex cursor-pointer items-start gap-2.5 rounded-[3px] px-2.5 py-2 text-[13px] transition-colors hover:bg-base-200 focus-within:bg-base-200"
                >
                  <.icon
                    name="hero-arrow-up-tray"
                    class="mt-0.5 size-4 shrink-0 text-base-content/75"
                  />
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

          <button
            id="search-button"
            type="button"
            data-drawer-close
            phx-click="open_search"
            aria-label={gettext("Search")}
            aria-keyshortcuts="Control+K Meta+K"
            title={gettext("Search (Ctrl+K)")}
            class="flex size-[34px] cursor-pointer items-center justify-center rounded-[3px] text-base-content/65 transition-colors hover:bg-base-300 hover:text-base-content"
          >
            <.icon name="hero-magnifying-glass" class="size-4" />
          </button>

          <div class="my-1 h-px w-5 bg-(--color-border-strong)" aria-hidden="true"></div>

          <%!-- Tree view of the open document --%>
          <.rail_scope_button
            id="sidebar-scope-tree"
            scope="tree"
            icon="tree"
            label={gettext("Sub-documents")}
            active?={@sidebar_scope == :tree}
            indicator?={@has_tree?}
          />

          <div class="my-1 h-px w-5 bg-(--color-border-strong)" aria-hidden="true"></div>

          <%!-- 4 global scopes: Recent, My documents, Shared, Trash --%>
          <.rail_scope_button
            :for={{name, {label, icon, _empty}} <- PadocsWeb.SearchModal.scopes()}
            id={"sidebar-scope-#{name}"}
            scope={Atom.to_string(name)}
            icon={icon}
            label={label}
            active?={name == @sidebar_scope}
          />

          <div class="flex-1" />

          <button
            id="sidebar-toggle"
            type="button"
            data-sidebar-toggle
            aria-controls="sidebar"
            aria-expanded="true"
            aria-label={gettext("Toggle the menu")}
            title={gettext("Toggle the menu (Ctrl+\\)")}
            class="hidden size-[34px] cursor-pointer items-center justify-center rounded-[3px] text-base-content/65 transition-colors hover:bg-base-300 hover:text-base-content lg:inline-flex"
          >
            <.icon name="sidebar" class="size-4" />
          </button>

          <div id="account" class="pt-1">
            <.link
              id="preferences-link"
              navigate={~p"/preferences"}
              title={@current_user.email}
              class="flex size-7 items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-base-300 font-mono text-[11px] font-medium uppercase text-base-content no-underline transition-colors hover:border-base-content"
            >
              <span aria-hidden="true">{String.first(to_string(@current_user.email))}</span>
              <span class="sr-only">{@current_user.email}</span>
            </.link>
          </div>
        </nav>

        <%!-- 2. Unified sidebar showing either the selected list scope or the
             open document's sub-documents tree --%>
        <aside
          id="sidebar"
          class={[
            "relative flex h-full w-64 flex-col border-r border-(--color-border) bg-(--color-chrome) px-3 py-3 lg:w-(--sidebar-width)",
            "lg:group-data-[ready]/drawer:transition-[margin-left,visibility] lg:duration-200 lg:ease-out",
            "lg:group-data-[resizing]/drawer:transition-none",
            "lg:group-data-[collapsed]/drawer:pointer-events-none lg:group-data-[collapsed]/drawer:invisible lg:group-data-[collapsed]/drawer:-ml-(--sidebar-width)"
          ]}
        >
          <div class="mb-3 flex items-center justify-between gap-2 px-1">
            <span class="font-pixel text-[13.5px] uppercase tracking-wider text-base-content">
              padocs
            </span>
            <div class="flex items-center gap-1.5">
              <span
                id="sidebar-scope-badge"
                class="rounded-[2px] border border-(--color-border) bg-(--color-surface-subtle) px-1.5 py-0.5 font-mono text-[10px] uppercase tracking-wider text-base-content/70"
              >
                {scope_short_label(@sidebar_scope)}
              </span>
              <label
                for="sidebar-drawer"
                aria-label={gettext("Close the menu")}
                class="flex size-6 cursor-pointer items-center justify-center rounded-[3px] text-base-content/70 hover:bg-base-300 hover:text-base-content lg:hidden"
              >
                <.icon name="hero-x-mark-micro" class="size-4" />
              </label>
            </div>
          </div>

          <p class="mb-1.5 px-1.5 font-mono text-[10.5px] uppercase tracking-wider text-base-content/65">
            {scope_label(@sidebar_scope)}
          </p>

          <%!-- Document list (Recent / Own / Shared / Trash) --%>
          <nav
            id="sidebar-list"
            aria-label={scope_label(@sidebar_scope)}
            class={["min-h-0 min-w-0 flex-1 overflow-y-auto", @sidebar_scope == :tree && "hidden"]}
          >
            <ul id="sidebar-documents" class="menu w-full gap-0.5 p-0">
              <li class="hidden px-1.5 py-1 text-xs text-base-content/60 only:block">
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
                  title={document.title || gettext("Untitled")}
                  data-drawer-close
                  class={[
                    "group flex w-full min-w-0 items-center gap-2 rounded-[3px] border border-transparent px-2 py-1.5 text-[13px] transition-colors hover:bg-base-300 hover:text-base-content",
                    if(@document && @document.id == document.id,
                      do:
                        "menu-active border-(--color-border) bg-base-100 font-medium text-base-content shadow-2xs",
                      else: "text-base-content/75"
                    )
                  ]}
                >
                  <span
                    class={[
                      "size-1.5 shrink-0 rounded-full",
                      if(@document && @document.id == document.id,
                        do: "bg-primary",
                        else: "bg-(--color-border-strong)"
                      )
                    ]}
                    aria-hidden="true"
                  ></span>
                  <span class="min-w-0 flex-1 truncate">
                    {document.title || gettext("Untitled")}
                  </span>
                </.link>
                <div
                  :if={@sidebar_scope == :trash}
                  title={document.title || gettext("Untitled")}
                  class="group flex w-full min-w-0 items-center gap-2 rounded-[3px] px-2 py-1.5 text-[13px] text-base-content/65 hover:bg-transparent"
                >
                  <.icon name="hero-document-text" class="size-3.5 shrink-0" />
                  <span class="min-w-0 flex-1 truncate">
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
                    class="flex size-5 shrink-0 cursor-pointer items-center justify-center rounded-[2px] opacity-65 transition-opacity hover:bg-base-300 hover:opacity-100"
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
              class="mt-2 block cursor-pointer px-2 font-mono text-xs text-base-content/65 decoration-dotted underline-offset-2 transition-colors hover:text-base-content hover:underline"
            >
              {gettext("Show more")}
            </button>
            <%!-- Deleting for good is done in the search's trash --%>
            <.link
              :if={@sidebar_scope == :trash and @document}
              id="sidebar-open-trash"
              patch={~p"/documents/#{@document.id}?search=trash"}
              data-drawer-close
              class="mt-2 block px-2 font-mono text-xs text-base-content/65 decoration-dotted underline-offset-2 hover:text-base-content hover:underline"
            >
              {gettext("Manage the trash")}
            </.link>
          </nav>

          <%!-- Sub-documents tree view (kept mounted so drag-and-drop and
               DOM updates stay live across scope switches) --%>
          <div
            id="sidebar-tree"
            class={["min-h-0 min-w-0 flex-1 overflow-y-auto", @sidebar_scope != :tree && "hidden"]}
          >
            <.document_tree
              document={@document}
              ancestors={@ancestors}
              documents={@documents}
              children={@children}
              loaded={@loaded}
              expanded={@expanded}
              user_id={@current_user.id}
              active_empty?={@active_empty?}
              deleting={@deleting}
            />
          </div>
        </aside>
      </div>
    </div>

    <%!-- Dragged, or moved with the arrows, to resize the sidebar; a double
         click gives it back its default width. --%>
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
        "group/handle fixed inset-y-0 left-[calc(3rem+var(--sidebar-width)-0.375rem)] z-30 hidden w-3",
        "cursor-col-resize touch-none focus-visible:outline-none lg:block lg:group-data-[collapsed]/drawer:hidden"
      ]}
    >
      <span class={[
        "absolute inset-y-0 left-1 w-0.5 transition-colors",
        "group-hover/handle:bg-primary/50 group-focus-visible/handle:bg-primary",
        "group-data-[resizing]/drawer:bg-primary"
      ]}></span>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :scope, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :active?, :boolean, required: true
  attr :indicator?, :boolean, default: false

  defp rail_scope_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      data-rail-scope
      phx-click="pick_sidebar_scope"
      phx-value-scope={@scope}
      aria-label={@label}
      title={@label}
      aria-current={to_string(@active?)}
      class={[
        "relative flex size-[34px] cursor-pointer items-center justify-center rounded-[3px] border transition-colors",
        if(@active?,
          do: "border-(--color-border) bg-base-100 text-base-content shadow-2xs",
          else: "border-transparent text-base-content/60 hover:bg-base-300 hover:text-base-content"
        )
      ]}
    >
      <span
        :if={@active?}
        class="absolute top-1.5 bottom-1.5 -left-[7px] w-[3px] rounded-r-[2px] bg-primary"
        aria-hidden="true"
      ></span>
      <.icon name={@icon} class="size-4" />
      <span
        :if={@indicator? and !@active?}
        class="absolute top-1.5 right-1.5 size-[5px] rounded-full bg-primary"
        aria-hidden="true"
      ></span>
    </button>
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
      <ul id="documents" class="menu w-full gap-0.5 p-0">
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
        class="mt-2 hidden items-center justify-center gap-1.5 rounded-[3px] border border-dashed border-(--color-border-strong) px-3 py-2 font-mono text-xs text-base-content/70 transition-colors group-data-[dragging=root]/tree:flex data-[drop-over]:border-primary data-[drop-over]:bg-accent data-[drop-over]:text-base-content"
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
          "group flex items-center gap-1 rounded-[3px] border border-transparent px-1.5 py-1 text-[13px] transition-[opacity,box-shadow,background-color] duration-150",
          "hover:bg-base-300 hover:text-base-content",
          "data-[drop-over=into]:bg-accent data-[drop-over=into]:ring-1 data-[drop-over=into]:ring-primary data-[drop-over=into]:ring-inset",
          "data-[drop-over=before]:shadow-[inset_0_2px_0_0_var(--color-primary)]",
          "data-[drop-over=after]:shadow-[inset_0_-2px_0_0_var(--color-primary)]",
          "data-[dragged]:opacity-40",
          if(@active_id == document.id,
            do:
              "menu-active border-(--color-border) bg-base-100 font-medium text-base-content shadow-2xs",
            else: "text-base-content/75"
          )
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
        <span
          :if={!MapSet.member?(@foldable, document.id)}
          class="flex size-5 shrink-0 items-center justify-center"
        >
          <span
            class={[
              "size-1.5 rounded-full",
              if(@active_id == document.id, do: "bg-primary", else: "bg-(--color-border-strong)")
            ]}
            aria-hidden="true"
          ></span>
        </span>
        <.link
          patch={~p"/documents/#{document.id}"}
          draggable="false"
          data-drawer-close
          title={document.title || gettext("Untitled")}
          class="flex min-w-0 flex-1 items-center gap-1.5"
        >
          <span class="truncate">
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
          data-drawer-close
          phx-click="new_sub_document"
          phx-value-id={document.id}
          title={gettext("New sub-document")}
          aria-label={
            gettext("New sub-document of “%{title}”", title: document.title || gettext("Untitled"))
          }
          class="flex size-5 shrink-0 cursor-pointer items-center justify-center rounded-[2px] opacity-0 transition-opacity group-hover:opacity-65 hover:bg-base-300 hover:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-65"
        >
          <.icon name="hero-plus-micro" class="size-3.5" />
        </button>
      </div>
      <ul
        :if={@children[document.id] && MapSet.member?(@expanded, document.id)}
        class="mt-0.5 ml-3 border-l border-(--color-border-strong) pl-2.5"
      >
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
        if(@countdown, do: "text-error", else: "text-base-content/55")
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

  defp sidebar_documents(:tree, _recent_ids, _scope_ids, _documents, _trash), do: []

  defp sidebar_documents(:recent, recent_ids, _scope_ids, documents, _trash),
    do: for(id <- recent_ids, document = documents[id], do: document)

  defp sidebar_documents(:trash, _recent_ids, _scope_ids, _documents, trash), do: trash

  defp sidebar_documents(_scope, _recent_ids, scope_ids, documents, _trash) do
    for(id <- scope_ids, document = documents[id], do: document)
    |> Enum.sort_by(& &1.updated_at, {:desc, DateTime})
  end

  defp scope_label(:tree), do: gettext("Sub-documents")
  defp scope_label(scope), do: PadocsWeb.SearchModal.scopes() |> Keyword.fetch!(scope) |> elem(0)

  defp scope_short_label(:tree), do: gettext("Tree")
  defp scope_short_label(:recent), do: gettext("Recent")
  defp scope_short_label(:own), do: gettext("Mine")
  defp scope_short_label(:shared), do: gettext("Shared")
  defp scope_short_label(:trash), do: gettext("Trash")
  defp scope_short_label(scope), do: scope_label(scope)

  defp scope_empty_text(:tree), do: ""

  defp scope_empty_text(scope),
    do: PadocsWeb.SearchModal.scopes() |> Keyword.fetch!(scope) |> elem(2)

  # The first level of the tree: the highest of the open document's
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

  defp toggle_new_menu do
    JS.toggle(
      to: "#new-document-menu",
      in:
        {"transition ease-out duration-100", "opacity-0 -translate-x-1",
         "opacity-100 translate-x-0"},
      out: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#new-document-more")
  end

  defp hide_new_menu do
    JS.hide(
      to: "#new-document-menu",
      transition: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.set_attribute({"aria-expanded", "false"}, to: "#new-document-more")
  end
end
