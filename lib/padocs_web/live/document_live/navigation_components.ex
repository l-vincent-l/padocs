defmodule PadocsWeb.DocumentLive.NavigationComponents do
  @moduledoc """
  The ways around a document of `PadocsWeb.DocumentLive` other than its
  breadcrumb: the "+" menu (a new document, a sub-document, an import), and
  the panel of its tree, opened on demand to see the whole of it and to
  reorganize it by drag and drop (the `.DocumentTree` colocated hook). The
  lists of the documents are a page of their own, `PadocsWeb.DocumentsLive`.
  """
  use PadocsWeb, :html

  alias Padocs.Document.Policy

  attr :document, :any, required: true
  attr :can_edit?, :boolean, required: true

  @doc "The \"+\" button of the bar, and its menu: create or import."
  def new_document_menu(assigns) do
    ~H"""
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
          "flex size-7 cursor-pointer items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-base-100 text-base-content transition-colors",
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
        class="absolute top-[calc(100%+6px)] right-0 z-50 hidden w-60 rounded-[4px] border border-(--color-border-strong) bg-base-100 p-1 shadow-pop"
      >
        <li>
          <button
            id="new-document"
            type="button"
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
    """
  end

  attr :current_user, :map, required: true
  attr :document, :any, required: true
  attr :ancestors, :list, required: true
  attr :documents, :map, required: true
  attr :children, :map, required: true
  attr :loaded, :any, required: true
  attr :expanded, :any, required: true
  attr :active_empty?, :boolean, required: true
  attr :deleting, :any, required: true

  @doc """
  The panel of the open document's tree, beside it on a large screen, over it
  on a small one. Always rendered, so that the tree's drag and drop stays
  live: the `.TreePanel` hook of the page shows it (`data-tree-open` on the
  workspace).
  """
  def tree_panel(assigns) do
    ~H"""
    <button
      id="tree-backdrop"
      type="button"
      data-tree-toggle
      tabindex="-1"
      aria-hidden="true"
      class="fixed inset-x-0 top-12 bottom-0 z-30 hidden bg-black/30 group-data-[tree-open]/workspace:block lg:!hidden"
    ></button>
    <aside
      id="tree-panel"
      aria-labelledby="tree-panel-title"
      class={[
        "hidden flex-col border-r border-(--color-border) bg-(--color-chrome) group-data-[tree-open]/workspace:flex",
        "max-lg:fixed max-lg:top-12 max-lg:bottom-0 max-lg:left-0 max-lg:z-40 max-lg:w-[min(20rem,85vw)] max-lg:shadow-pop",
        "lg:sticky lg:top-12 lg:h-[calc(100dvh-3rem)] lg:w-72 lg:shrink-0"
      ]}
    >
      <div class="flex h-10 shrink-0 items-center justify-between gap-2 px-3 pt-1">
        <h2
          id="tree-panel-title"
          class="font-mono text-[10.5px] uppercase tracking-wider text-base-content/70"
        >
          {gettext("Document tree")}
        </h2>
        <button
          id="tree-panel-close"
          type="button"
          data-tree-toggle
          aria-label={gettext("Close the tree")}
          title={gettext("Close the tree (Ctrl+\\)")}
          class="flex size-6 cursor-pointer items-center justify-center rounded-[3px] text-base-content/70 transition-colors hover:bg-base-300 hover:text-base-content"
        >
          <.icon name="hero-x-mark-micro" class="size-4" />
        </button>
      </div>
      <div class="min-h-0 flex-1 overflow-y-auto px-2 pb-3">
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
      <ul id="documents" class="menu w-full gap-0.5 p-0 [&_li]:max-w-full">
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
      // Drags a document of the tree: into another, before or after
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
          "group flex w-full min-w-0 items-center gap-1 rounded-[3px] border border-transparent px-1.5 py-1 text-[13px] transition-[opacity,box-shadow,background-color] duration-150",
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
          data-tree-close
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
          data-tree-close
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
        {"transition ease-out duration-100", "opacity-0 -translate-y-1",
         "opacity-100 translate-y-0"},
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
