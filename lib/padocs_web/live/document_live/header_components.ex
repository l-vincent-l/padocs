defmodule PadocsWeb.DocumentLive.HeaderComponents do
  @moduledoc """
  Top-bar breadcrumb (with its `.Breadcrumb` colocated hook), document tags,
  actions menu, and BlockNote editor container for `PadocsWeb.DocumentLive`.
  """
  use PadocsWeb, :html

  import PadocsWeb.DocumentComponents, only: [tag_badge: 1]

  alias Padocs.Document.Policy

  attr :document, :any, required: true
  attr :ancestors, :list, required: true, doc: "the parents of the document, the highest first"
  attr :documents, :map, required: true, doc: "the documents listed, by id"
  attr :children, :map, required: true, doc: "the sub-documents of each document's id"
  attr :can_edit?, :boolean, required: true
  attr :history_open?, :boolean, required: true

  # The path to the open document, in the top bar, while its tree is not
  # shown on the page. The first document is a link; each next one, with the
  # › before it, is one zone opening the list of its parent's sub-documents
  # (itself marked), with, for an editor, a button creating one. After the open
  # document: "› …" for its own sub-documents, or "› +" creating the first one.
  # The menus are popovers, out of the path, which scrolls sideways when too
  # long; the Breadcrumb hook puts each under its button.
  def breadcrumb(assigns) do
    children = assigns.children
    path = assigns.ancestors ++ [assigns.document]

    assigns =
      assign(assigns,
        path: path,
        menus:
          path
          |> Enum.with_index()
          |> Enum.map(fn {crumb, index} ->
            %{
              crumb: crumb,
              next_id: Enum.at(path, index + 1) && Enum.at(path, index + 1).id,
              documents: Map.get(children, crumb.id, []),
              can_add?:
                if(crumb.id == assigns.document.id,
                  do: assigns.can_edit?,
                  else: Policy.can?(Map.get(assigns.documents, crumb.id, crumb).role, :write)
                )
            }
          end)
          |> Enum.filter(&(&1.documents != [] or &1.next_id != nil))
      )

    ~H"""
    <nav
      id="breadcrumb"
      phx-hook=".Breadcrumb"
      aria-label={gettext("Path to the document")}
      class={[
        "flex min-w-0 flex-1 items-center gap-0.5 overflow-x-auto text-xs text-base-content/70 [scrollbar-width:none]",
        "data-[scrolled]:[mask-image:linear-gradient(to_right,transparent,black_1.5rem)]",
        !@history_open? && "group-data-[tree-pinned]/drawer:invisible"
      ]}
    >
      <%!-- The first document: a link. Each next one, with the › before
           it: one zone opening the list of the documents of its level, its
           parent's sub-documents, itself marked in it. --%>
      <%= for {crumb, parent} <- Enum.zip(@path, [nil | @path]) do %>
        <.link
          :if={is_nil(parent) and crumb.id != @document.id}
          id={"breadcrumb-#{crumb.id}"}
          patch={~p"/documents/#{crumb.id}"}
          class="max-w-40 shrink-0 truncate px-1 py-1 decoration-dotted underline-offset-2 hover:text-base-content hover:underline"
        >
          {crumb.title || gettext("Untitled")}
        </.link>
        <span
          :if={is_nil(parent) and crumb.id == @document.id}
          id="breadcrumb-current"
          aria-current="page"
          class="max-w-48 shrink-0 truncate px-1 py-1 font-medium text-base-content"
        >
          {crumb.title || gettext("Untitled")}
        </span>
        <button
          :if={parent}
          id={if(crumb.id == @document.id, do: "breadcrumb-current", else: "breadcrumb-#{crumb.id}")}
          type="button"
          popovertarget={"breadcrumb-menu-#{parent.id}"}
          aria-current={crumb.id == @document.id && "page"}
          aria-label={
            gettext("Sub-documents of “%{title}”", title: parent.title || gettext("Untitled"))
          }
          class={[
            "flex h-7 min-w-0 shrink-0 cursor-pointer items-center gap-0.5 pr-1.5 hover:bg-base-200 hover:text-base-content",
            crumb.id == @document.id && "font-medium text-base-content"
          ]}
        >
          <.icon name="hero-chevron-right-micro" class="size-4 shrink-0" />
          <span class={["truncate", if(crumb.id == @document.id, do: "max-w-48", else: "max-w-40")]}>
            {crumb.title || gettext("Untitled")}
          </span>
        </button>
      <% end %>
      <button
        :if={Map.has_key?(@children, @document.id)}
        id="breadcrumb-sub-documents"
        type="button"
        popovertarget={"breadcrumb-menu-#{@document.id}"}
        aria-label={gettext("Sub-documents")}
        title={gettext("Sub-documents")}
        class="flex h-6 shrink-0 cursor-pointer items-center justify-center px-1.5 tracking-widest hover:bg-base-200 hover:text-base-content"
      >
        <.icon name="hero-chevron-right-micro" class="size-4" />…
      </button>
      <button
        :if={!Map.has_key?(@children, @document.id) and @can_edit?}
        id="breadcrumb-new"
        type="button"
        phx-click="new_sub_document"
        phx-value-id={@document.id}
        aria-label={gettext("New sub-document")}
        title={gettext("New sub-document")}
        class="flex h-6 shrink-0 cursor-pointer items-center justify-center px-1.5 hover:bg-base-200 hover:text-base-content"
      >
        <.icon name="hero-chevron-right-micro" class="size-4" />
        <.icon name="hero-plus-micro" class="size-4" />
      </button>
    </nav>
    <div
      :for={menu <- @menus}
      id={"breadcrumb-menu-#{menu.crumb.id}"}
      popover
      class="fixed inset-auto m-0 w-64 max-w-[calc(100vw-1rem)] border-2 border-base-content bg-base-100 py-1 text-sm text-base-content shadow-hard"
    >
      <ul class="max-h-80 overflow-y-auto">
        <li :for={document <- menu.documents}>
          <.link
            id={"breadcrumb-menu-#{menu.crumb.id}-#{document.id}"}
            patch={~p"/documents/#{document.id}"}
            aria-current={to_string(document.id == menu.next_id)}
            class="flex min-w-0 items-center gap-2 px-3 py-1.5 hover:bg-base-200 aria-[current=true]:font-medium"
          >
            <.icon name="hero-document-text" class="size-4 shrink-0" />
            <span class="truncate">{document.title || gettext("Untitled")}</span>
          </.link>
        </li>
      </ul>
      <div class="mt-1 border-t-2 border-dotted border-base-content/30 pt-1 text-xs text-base-content/70">
        <button
          :if={menu.can_add?}
          id={"breadcrumb-menu-#{menu.crumb.id}-new"}
          type="button"
          phx-click="new_sub_document"
          phx-value-id={menu.crumb.id}
          class="flex w-full cursor-pointer items-center gap-2 px-3 py-1.5 text-left hover:bg-base-200 hover:text-base-content"
        >
          <.icon name="hero-plus-micro" class="size-4" /> {gettext("New sub-document")}
        </button>
        <button
          id={"breadcrumb-menu-#{menu.crumb.id}-pin"}
          type="button"
          data-tree-pin
          class="flex w-full cursor-pointer items-center gap-2 px-3 py-1.5 text-left hover:bg-base-200 hover:text-base-content"
        >
          <.icon name="hero-arrow-left-end-on-rectangle-micro" class="size-4" />
          {gettext("Show the tree on the page")}
        </button>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Breadcrumb">
      // Keeps the end of the path in view, fading its start out once
      // scrolled (data-scrolled), and puts each menu of the path
      // (a popover, see breadcrumb/1) under the button opening it, within
      // the screen; a document chosen or created closes it. Attributes set
      // through this.js(), so that LiveView's patches keep them.
      export default {
        mounted() {
          this.toEnd()
          this.onToggle = e => {
            if (e.newState !== "open" || !e.target.id?.startsWith("breadcrumb-menu-")) return
            const button = document.querySelector(`[popovertarget="${e.target.id}"]`)
            if (!button) return
            const rect = button.getBoundingClientRect()
            const width = e.target.offsetWidth || 256
            const left = Math.max(8, Math.min(rect.left, window.innerWidth - width - 8))
            this.js().setAttribute(e.target, "style", `top: ${rect.bottom + 4}px; left: ${left}px`)
          }
          this.onClick = e => {
            const menu = e.target.closest('[popover][id^="breadcrumb-menu-"]')
            if (menu && e.target.closest("a, [phx-click]")) menu.hidePopover()
          }
          document.addEventListener("beforetoggle", this.onToggle, true)
          document.addEventListener("click", this.onClick)
          this.el.addEventListener("scroll", () => this.markScrolled(), {passive: true})
        },
        updated() {
          this.toEnd()
        },
        destroyed() {
          document.removeEventListener("beforetoggle", this.onToggle, true)
          document.removeEventListener("click", this.onClick)
        },
        toEnd() {
          this.el.scrollLeft = this.el.scrollWidth
          this.markScrolled()
        },
        markScrolled() {
          if (this.el.scrollLeft > 0) this.js().setAttribute(this.el, "data-scrolled", "")
          else this.js().removeAttribute(this.el, "data-scrolled")
        }
      }
    </script>
    """
  end

  attr :tags, :any, required: true
  attr :tag_count, :integer, required: true
  attr :can_edit?, :boolean, required: true
  attr :adding_tag?, :boolean, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :suggestions, :list, required: true

  # The tags of the document, and for an editor, the button or the field to add
  # one (Enter adds it, Escape or leaving the field cancels).
  def tags(assigns) do
    ~H"""
    <ul id="tags" phx-update="stream" class="flex flex-wrap items-center gap-1.5">
      <li :for={{id, tag} <- @tags} id={id} class="flex">
        <.tag_badge tag={tag} class="group">
          <:label>
            <button
              type="button"
              phx-click="search_tag"
              phx-value-id={tag.id}
              title={gettext("Documents with the tag “%{tag}”", tag: tag.label)}
              class="cursor-pointer decoration-dotted underline-offset-2 hover:underline"
            >
              {tag.label}
            </button>
          </:label>
          <button
            :if={@can_edit?}
            type="button"
            phx-click="remove_tag"
            phx-value-id={tag.id}
            aria-label={gettext("Remove the tag “%{tag}”", tag: tag.label)}
            class={[
              "-my-1 -mr-1.5 inline-flex size-6 cursor-pointer items-center justify-center opacity-0 transition-opacity group-hover:opacity-70 hover:opacity-100",
              "focus-visible:opacity-100 [@media(hover:none)]:opacity-70"
            ]}
          >
            <.icon name="hero-x-mark-micro" class="size-3" />
          </button>
        </.tag_badge>
      </li>
    </ul>
    <%= if @can_edit? do %>
      <%= if @adding_tag? do %>
        <.form
          for={@form}
          id="tag-form"
          phx-submit="add_tag"
          phx-window-keydown="close_tag_form"
          phx-key="Escape"
        >
          <input
            id="tag-label"
            name="label"
            value={@form[:label].value}
            list="tag-suggestions"
            placeholder={gettext("New tag")}
            maxlength="40"
            autocomplete="off"
            phx-mounted={JS.focus()}
            phx-blur="close_tag_form"
            aria-label={gettext("New tag")}
            class="h-5 w-32 border-b border-base-content/40 bg-transparent px-1 text-[0.6875rem] outline-none placeholder:text-base-content/40 focus:border-base-content"
          />
          <datalist id="tag-suggestions">
            <option :for={label <- @suggestions} value={label}></option>
          </datalist>
        </.form>
      <% else %>
        <button
          id="add-tag"
          type="button"
          phx-click="open_tag_form"
          title={gettext("Add a tag")}
          class={[
            "-ml-1 inline-flex h-5 cursor-pointer items-center gap-0.5 px-1 text-xs text-base-content/70",
            "transition-colors hover:text-base-content"
          ]}
        >
          <.icon name="hero-plus-micro" class="size-3.5" />
          <span :if={@tag_count == 0}>{gettext("Add a tag")}</span>
          <span :if={@tag_count > 0} class="sr-only">{gettext("Add a tag")}</span>
        </button>
      <% end %>
    <% end %>
    """
  end

  attr :document, :any, required: true
  attr :can_share?, :boolean, required: true

  # The menu of the document's actions: exporting it, and for its owner,
  # sharing, moving it, and putting it in the trash. Opened and closed in the
  # browser; closed by a click outside or Escape.
  def document_actions(assigns) do
    ~H"""
    <div id="document-actions" class="relative ml-auto" phx-click-away={hide_actions()}>
      <button
        id="document-actions-button"
        type="button"
        aria-haspopup="menu"
        aria-expanded="false"
        aria-controls="document-actions-menu"
        aria-label={gettext("Actions of the document")}
        title={if(@can_share?, do: gettext("Share, move, export…"), else: gettext("Export…"))}
        phx-click={toggle_actions()}
        class="btn btn-sm btn-square border-base-content bg-base-100 hover:bg-primary hover:text-primary-content aria-expanded:bg-primary aria-expanded:text-primary-content"
      >
        <.icon name="hero-ellipsis-horizontal" class="size-5" />
      </button>
      <div
        id="document-actions-menu"
        role="menu"
        aria-labelledby="document-actions-button"
        phx-window-keydown={hide_actions()}
        phx-key="Escape"
        class="absolute right-0 top-full z-30 mt-2 hidden w-60 border-2 border-base-content bg-base-100 py-1 shadow-hard"
      >
        <%= if @can_share? do %>
          <.action_item id="share-button" icon="hero-user-plus" event="toggle_share">
            {gettext("Share…")}
          </.action_item>
          <.action_item id="move-button" icon="hero-arrows-right-left" event="open_move">
            {gettext("Move to…")}
          </.action_item>
          <div class="my-1 border-t-2 border-dotted border-base-content/30"></div>
        <% end %>
        <.action_item id="history-button" icon="hero-clock" event="open_history">
          {gettext("History…")}
        </.action_item>
        <div class="my-1 border-t-2 border-dotted border-base-content/30"></div>
        <p class="px-3 pt-1.5 pb-0.5 text-xs text-base-content/70">{gettext("Export as")}</p>
        <%!-- PDF, Markdown and Typst: made on the server, downloaded; Word and
             OpenDocument: made from the editor (see the DocumentEditor hook) --%>
        <.export_link document={@document} format="pdf" icon="hero-document-arrow-down">
          PDF
        </.export_link>
        <.export_item format="docx" icon="hero-document-text">Word (.docx)</.export_item>
        <.export_item format="odt" icon="hero-document-text">OpenDocument (.odt)</.export_item>
        <.export_link document={@document} format="md" icon="hero-hashtag">
          Markdown (.md)
        </.export_link>
        <.export_link document={@document} format="typ" icon="hero-code-bracket">
          Typst (.typ)
        </.export_link>
        <div :if={@can_share?} class="my-1 border-t-2 border-dotted border-base-content/30"></div>
        <button
          :if={@can_share?}
          id="trash-button"
          type="button"
          role="menuitem"
          phx-click={hide_actions() |> JS.push("trash_document")}
          data-confirm={gettext("Put this document and its sub-documents in the trash?")}
          class="flex w-full cursor-pointer items-center gap-2.5 px-3 py-2 text-left text-sm text-error transition-colors hover:bg-base-200 focus-visible:bg-base-300/60 focus-visible:outline-none"
        >
          <.icon name="hero-trash" class="size-4 shrink-0" /> {gettext("Put in the trash")}
        </button>
      </div>
    </div>
    """
  end

  attr :document, :map, required: true
  attr :current_user, :map, required: true
  attr :can_edit?, :boolean, required: true

  # Managed by the DocumentEditor hook: LiveView must not touch it. Its id
  # changes with the document so that LiveView replaces it, and the hook mounts
  # a new editor. The skeleton is removed and the editor shown once the content
  # is loaded. No ids inside: morphdom would move the previous editor's nodes
  # into the new element.
  def editor_pane(assigns) do
    ~H"""
    <div
      id={"document-editor-#{@document.id}"}
      class={["flex-1 w-full pb-16", @can_edit? && "cursor-text"]}
      phx-hook="DocumentEditor"
      phx-update="ignore"
      data-document-id={@document.id}
      data-user-id={@current_user.id}
      data-user-name={@current_user.email}
      data-editable={to_string(@can_edit?)}
      data-report-empty
    >
      <div
        data-skeleton
        role="status"
        aria-label={gettext("Loading the document")}
        class="mr-auto ml-(--reading-margin) flex w-full max-w-(--reading-width) flex-col gap-3 px-4 py-4 motion-safe:animate-pulse sm:px-[54px]"
      >
        <div class="h-4 w-3/4 bg-base-300"></div>
        <div class="h-4 w-full bg-base-300"></div>
        <div class="h-4 w-5/6 bg-base-300"></div>
        <div class="h-4 w-2/5 bg-base-300"></div>
        <div class="mt-4 h-4 w-11/12 bg-base-300"></div>
        <div class="h-4 w-2/3 bg-base-300"></div>
      </div>
      <div data-editor hidden></div>
      <%!-- State of the sync with the server, set by the editor in data-state:
           hidden while all is well, shown when the connection is lost or the
           document's server does not answer, then briefly once synced again
           (see assets/js/blocknote/sync_status.ts). --%>
      <div
        data-sync-status
        data-state="hidden"
        role="status"
        aria-live="polite"
        class={[
          "group pointer-events-none fixed bottom-5 left-1/2 z-30 -translate-x-1/2",
          "flex max-w-[calc(100vw-2rem)] items-center gap-2 border-2 border-base-content px-3 py-1.5",
          "text-sm font-medium shadow-hard-sm",
          "bg-base-100 text-base-content transition duration-300 ease-out",
          "data-[state=hidden]:translate-y-3 data-[state=hidden]:opacity-0",
          "data-[state=offline]:bg-warning data-[state=offline]:text-warning-content",
          "data-[state=server_down]:bg-error data-[state=server_down]:text-error-content",
          "data-[state=synced]:bg-success data-[state=synced]:text-success-content"
        ]}
      >
        <span class="hidden items-center gap-2 group-data-[state=offline]:inline-flex">
          <.icon name="hero-signal-slash" class="size-4 shrink-0" />
          {gettext("Offline — your edits are kept on this device")}
        </span>
        <span class="hidden items-center gap-2 group-data-[state=syncing]:inline-flex">
          <.icon name="hero-arrow-path" class="size-4 shrink-0 motion-safe:animate-spin" />
          {gettext("Syncing…")}
        </span>
        <span class="hidden items-center gap-2 group-data-[state=server_down]:inline-flex">
          <.icon name="hero-exclamation-triangle" class="size-4 shrink-0" />
          {gettext("The server does not answer, trying again soon")}
        </span>
        <span class="hidden items-center gap-2 group-data-[state=synced]:inline-flex">
          <.icon name="hero-check" class="size-4 shrink-0" /> {gettext("Synced")}
        </span>
      </div>
    </div>
    """
  end

  attr :document, :any, required: true
  attr :format, :string, required: true
  attr :icon, :string, required: true
  slot :inner_block, required: true

  # A file made on the server (see ExportController).
  defp export_link(assigns) do
    ~H"""
    <a
      id={"export-#{@format}"}
      href={~p"/documents/#{@document.id}/export/#{@format}"}
      download
      role="menuitem"
      class="flex w-full cursor-pointer items-center gap-2.5 px-3 py-2 text-left text-sm no-underline transition-colors hover:bg-base-200 focus-visible:bg-base-300/60 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0" />
      {render_slot(@inner_block)}
    </a>
    """
  end

  attr :format, :string, required: true
  attr :icon, :string, required: true
  slot :inner_block, required: true

  # A file made from the editor, in the browser.
  defp export_item(assigns) do
    ~H"""
    <button
      id={"export-#{@format}"}
      type="button"
      role="menuitem"
      phx-click={hide_actions() |> JS.push("export", value: %{format: @format})}
      class="flex w-full cursor-pointer items-center gap-2.5 px-3 py-2 text-left text-sm transition-colors hover:bg-base-200 focus-visible:bg-base-300/60 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0" />
      {render_slot(@inner_block)}
    </button>
    """
  end

  attr :id, :string, required: true
  attr :icon, :string, required: true
  attr :event, :string, required: true
  slot :inner_block, required: true

  defp action_item(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      role="menuitem"
      aria-haspopup="dialog"
      phx-click={hide_actions() |> JS.push(@event)}
      class="flex w-full cursor-pointer items-center gap-2.5 px-3 py-2 text-left text-sm transition-colors hover:bg-base-200 focus-visible:bg-base-300/60 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0" />
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp toggle_actions do
    JS.toggle(
      to: "#document-actions-menu",
      in:
        {"transition ease-out duration-100", "opacity-0 -translate-y-1",
         "opacity-100 translate-y-0"},
      out: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#document-actions-button")
    |> JS.focus_first(to: "#document-actions-menu")
  end

  defp hide_actions do
    JS.hide(
      to: "#document-actions-menu",
      transition: {"transition ease-in duration-75", "opacity-100", "opacity-0"}
    )
    |> JS.set_attribute({"aria-expanded", "false"}, to: "#document-actions-button")
  end
end
