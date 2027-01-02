defmodule PadocsWeb.DocumentLive.HeaderComponents do
  @moduledoc """
  Top-bar breadcrumb (with its `.Breadcrumb` colocated hook), live sync status
  pill with hover last-update tooltip, document tags, actions menu, and
  BlockNote editor container for `PadocsWeb.DocumentLive`.
  """
  use PadocsWeb, :html

  import PadocsWeb.DocumentComponents, only: [tag_badge: 1]

  alias Padocs.Document.Policy

  attr :document, :any, required: true
  attr :ancestors, :list, required: true, doc: "the parents of the document, the highest first"
  attr :documents, :map, required: true, doc: "the documents listed, by id"
  attr :children, :map, required: true, doc: "the sub-documents of each document's id"
  attr :can_edit?, :boolean, required: true

  def breadcrumb(assigns) do
    children = assigns.children
    path = assigns.ancestors ++ [assigns.document]

    assigns =
      assign(assigns,
        path: path,
        sub_document_count: length(Map.get(children, assigns.document.id, [])),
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
        "flex min-w-0 flex-initial items-center gap-0.5 overflow-x-auto text-[12.5px] text-base-content/65 [scrollbar-width:none]",
        "data-[scrolled]:[mask-image:linear-gradient(to_right,transparent,black_1.5rem)]"
      ]}
    >
      <%= for {crumb, parent} <- Enum.zip(@path, [nil | @path]) do %>
        <.link
          :if={is_nil(parent) and crumb.id != @document.id}
          id={"breadcrumb-#{crumb.id}"}
          patch={~p"/documents/#{crumb.id}"}
          class="max-w-40 shrink-0 truncate rounded-[3px] px-1.5 py-1 transition-colors hover:bg-base-300 hover:text-base-content"
        >
          {crumb.title || gettext("Untitled")}
        </.link>
        <span
          :if={is_nil(parent) and crumb.id == @document.id}
          id="breadcrumb-current"
          aria-current="page"
          class="max-w-48 min-w-16 truncate px-1.5 py-1 font-medium text-base-content lg:max-w-80"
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
          class={
            [
              "flex h-7 cursor-pointer items-center gap-0.5 rounded-[3px] pr-1.5 transition-colors hover:bg-base-300 hover:text-base-content",
              # the open document's title gives way first, so that what follows
              # it (its sub-documents) stays in view on a narrow screen
              if(crumb.id == @document.id,
                do: "min-w-20 font-medium text-base-content",
                else: "min-w-0 shrink-0"
              )
            ]
          }
        >
          <.icon name="hero-chevron-right-micro" class="size-4 shrink-0 opacity-60" />
          <span class={[
            "truncate",
            if(crumb.id == @document.id, do: "max-w-48 lg:max-w-80", else: "max-w-40")
          ]}>
            {crumb.title || gettext("Untitled")}
          </span>
        </button>
      <% end %>
      <%!-- Says what it opens: "…" after the path read as a cut title --%>
      <button
        :if={@sub_document_count > 0}
        id="breadcrumb-sub-documents"
        type="button"
        popovertarget={"breadcrumb-menu-#{@document.id}"}
        class="flex h-6 shrink-0 cursor-pointer items-center gap-1 rounded-[3px] pr-1.5 transition-colors hover:bg-base-300 hover:text-base-content"
      >
        <.icon name="hero-chevron-right-micro" class="size-4 shrink-0 opacity-60" />
        <span class="hidden sm:inline">
          {ngettext("%{count} sub-document", "%{count} sub-documents", @sub_document_count)}
        </span>
        <span class="inline-flex items-center gap-0.5 sm:hidden">
          <.icon name="hero-document-duplicate-micro" class="size-3.5 opacity-70" />
          <span aria-hidden="true">{@sub_document_count}</span>
          <span class="sr-only">
            {ngettext("%{count} sub-document", "%{count} sub-documents", @sub_document_count)}
          </span>
        </span>
      </button>
      <button
        :if={!Map.has_key?(@children, @document.id) and @can_edit?}
        id="breadcrumb-new"
        type="button"
        phx-click="new_sub_document"
        phx-value-id={@document.id}
        aria-label={gettext("New sub-document")}
        title={gettext("New sub-document")}
        class="flex h-6 shrink-0 cursor-pointer items-center justify-center rounded-[3px] px-1.5 transition-colors hover:bg-base-300 hover:text-base-content"
      >
        <.icon name="hero-chevron-right-micro" class="size-4 opacity-60" />
        <.icon name="hero-plus-micro" class="size-3.5" />
      </button>
    </nav>
    <div
      :for={menu <- @menus}
      id={"breadcrumb-menu-#{menu.crumb.id}"}
      popover
      class="fixed inset-auto m-0 w-64 max-w-[calc(100vw-1rem)] rounded-[4px] border border-(--color-border-strong) bg-base-100 p-1 text-sm text-base-content shadow-pop"
    >
      <ul class="max-h-80 overflow-y-auto">
        <li :for={document <- menu.documents}>
          <.link
            id={"breadcrumb-menu-#{menu.crumb.id}-#{document.id}"}
            patch={~p"/documents/#{document.id}"}
            aria-current={to_string(document.id == menu.next_id)}
            class="flex min-w-0 items-center gap-2 rounded-[3px] px-2.5 py-1.5 text-[13px] transition-colors hover:bg-base-200 aria-[current=true]:bg-accent aria-[current=true]:font-medium"
          >
            <.icon name="hero-document-text" class="size-4 shrink-0 opacity-70" />
            <span class="truncate">{document.title || gettext("Untitled")}</span>
          </.link>
        </li>
      </ul>
      <div class="mt-1 border-t border-(--color-border) pt-1 text-xs text-base-content/70">
        <button
          :if={menu.can_add?}
          id={"breadcrumb-menu-#{menu.crumb.id}-new"}
          type="button"
          phx-click="new_sub_document"
          phx-value-id={menu.crumb.id}
          class="flex w-full cursor-pointer items-center gap-2 rounded-[3px] px-2.5 py-1.5 text-left transition-colors hover:bg-base-200 hover:text-base-content"
        >
          <.icon name="hero-plus-micro" class="size-4" /> {gettext("New sub-document")}
        </button>
        <button
          id={"breadcrumb-menu-#{menu.crumb.id}-tree"}
          type="button"
          data-tree-open
          aria-controls="tree-panel"
          class="flex w-full cursor-pointer items-center gap-2 rounded-[3px] px-2.5 py-1.5 text-left transition-colors hover:bg-base-200 hover:text-base-content"
        >
          <.icon name="tree" class="size-4" />
          {gettext("Show in the tree")}
        </button>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Breadcrumb">
      // Keeps the end of the path in view, also when the bar's width changes
      // (a phone turned, the menu resized), fading its start out once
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
          this.width = this.el.clientWidth
          this.observer = new ResizeObserver(() => {
            if (this.el.clientWidth === this.width) return
            this.width = this.el.clientWidth
            this.toEnd()
          })
          this.observer.observe(this.el)
        },
        updated() {
          this.toEnd()
        },
        destroyed() {
          document.removeEventListener("beforetoggle", this.onToggle, true)
          document.removeEventListener("click", this.onClick)
          this.observer.disconnect()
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

  attr :last_update, :any, required: true

  # The state of the document's sync, right after its path in the bar: a
  # quiet text while all is well, a tinted badge when offline or the server
  # is down (driven by sync_status.js via `[data-sync-indicator]`). A click
  # opens the history. The button itself lives inside a
  # `phx-update="ignore"` wrapper so LiveView patches never overwrite its live
  # `data-state`, while the sibling tooltip stays reactive for `@last_update`.
  def sync_indicator(assigns) do
    ~H"""
    <div class="group/sync relative inline-flex shrink-0">
      <span id="sync-pill-box" phx-update="ignore" class="inline-flex">
        <button
          id="sync-pill"
          type="button"
          data-sync-indicator
          data-state="syncing"
          aria-live="polite"
          phx-click="open_history"
          aria-describedby="last-update"
          class={[
            "group/state inline-flex h-7 min-w-5 cursor-pointer items-center justify-center gap-1.5 rounded-[3px] px-1 text-[12px] whitespace-nowrap text-base-content/65 transition-colors md:px-1.5",
            "decoration-dotted underline-offset-4 hover:text-base-content hover:underline",
            "data-[state=offline]:bg-warning/25 data-[state=offline]:text-base-content",
            "data-[state=server-down]:bg-error/15 data-[state=server-down]:text-error"
          ]}
        >
          <span
            class={[
              "size-1.5 shrink-0 rounded-full bg-success",
              "group-data-[state=syncing]/state:bg-base-content/50 group-data-[state=syncing]/state:motion-safe:animate-pulse",
              "group-data-[state=offline]/state:bg-warning",
              "group-data-[state=server-down]/state:bg-error"
            ]}
            aria-hidden="true"
          ></span>
          <span class="sr-only md:not-sr-only">
            <span class="hidden group-data-[state=synced]/state:inline">{gettext("Synced")}</span>
            <span class="hidden group-data-[state=syncing]/state:inline">{gettext("Syncing…")}</span>
            <span class="hidden group-data-[state=offline]/state:inline">{gettext("Offline")}</span>
            <span class="hidden group-data-[state=server-down]/state:inline">
              {gettext("Server down")}
            </span>
          </span>
        </button>
      </span>
      <div
        id="sync-tooltip"
        class={[
          "pointer-events-none absolute top-full left-0 z-40 pt-1.5 max-md:fixed max-md:inset-x-2 max-md:top-11",
          "translate-y-[-3px] opacity-0 transition duration-150 ease-out",
          "group-hover/sync:pointer-events-auto group-hover/sync:translate-y-0 group-hover/sync:opacity-100",
          "group-focus-within/sync:pointer-events-auto group-focus-within/sync:translate-y-0 group-focus-within/sync:opacity-100"
        ]}
      >
        <div class="min-w-52 rounded-[3px] border border-(--color-border-strong) bg-base-100 px-3 py-2 text-left shadow-pop md:w-max">
          <p id="last-update">
            <span class="block font-mono text-[10px] uppercase tracking-wider text-base-content/65">
              {gettext("Last update")}
            </span>
            <span class="mt-0.5 block font-mono text-xs tabular-nums text-base-content">
              {Calendar.strftime(@last_update, gettext("%m/%d/%Y %H:%M:%S"))} UTC
            </span>
          </p>
          <button
            id="sync-history-button"
            type="button"
            phx-click="open_history"
            class="mt-2 -mx-1.5 flex w-[calc(100%+0.75rem)] cursor-pointer items-center gap-1.5 rounded-[2px] border-t border-(--color-border) px-1.5 pt-1.5 pb-0.5 text-left text-[11.5px] text-base-content/75 transition-colors hover:bg-base-200 hover:text-base-content"
          >
            <.icon name="hero-clock" class="size-3.5 shrink-0" />
            <span>{gettext("Click to open history")}</span>
          </button>
        </div>
      </div>
    </div>
    """
  end

  attr :tags, :any, required: true
  attr :tag_count, :integer, required: true
  attr :can_edit?, :boolean, required: true
  attr :adding_tag?, :boolean, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :suggestions, :list, required: true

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
            class="h-5 w-32 border-b border-(--color-border-strong) bg-transparent px-1 font-mono text-[11px] outline-none placeholder:text-base-content/45 focus:border-primary"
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
            "inline-flex h-5 cursor-pointer items-center gap-0.5 rounded-[2px] border border-dashed border-transparent px-1.5 font-mono text-[11px] text-base-content/60",
            "transition-colors hover:border-(--color-border-strong) hover:bg-(--color-surface-subtle) hover:text-base-content"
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
  attr :can_edit?, :boolean, default: false

  attr :link_access_source, :map,
    default: nil,
    doc:
      "the document a link to write gives the user access through, see Document.link_access_source/2"

  # The menu of the document's actions: exporting it, history, and for its owner,
  # moving it and putting it in the trash (Share sits directly in the header).
  def document_actions(assigns) do
    ~H"""
    <div id="document-actions" class="relative" phx-click-away={hide_actions()}>
      <button
        id="document-actions-button"
        type="button"
        aria-haspopup="menu"
        aria-expanded="false"
        aria-controls="document-actions-menu"
        aria-label={gettext("Actions of the document")}
        title={if(@can_share?, do: gettext("Move, history, export…"), else: gettext("Export…"))}
        phx-click={toggle_actions()}
        class="inline-flex size-7 cursor-pointer items-center justify-center rounded-[3px] border border-(--color-border) bg-base-100 text-base-content transition-colors hover:border-(--color-border-strong) aria-expanded:border-primary aria-expanded:bg-accent"
      >
        <.icon name="hero-ellipsis-horizontal" class="size-4" />
      </button>
      <div
        id="document-actions-menu"
        role="menu"
        aria-labelledby="document-actions-button"
        phx-window-keydown={hide_actions()}
        phx-key="Escape"
        class="absolute right-0 top-full z-40 mt-1.5 hidden w-56 rounded-[4px] border border-(--color-border-strong) bg-base-100 p-1 shadow-pop"
      >
        <button
          :if={@can_edit?}
          id="new-sub-document"
          type="button"
          role="menuitem"
          phx-click={hide_actions() |> JS.push("new_sub_document", value: %{id: @document.id})}
          class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
        >
          <.icon name="hero-document-plus" class="size-4 shrink-0 text-base-content/70" />
          {gettext("New sub-document")}
        </button>
        <%= if @can_share? do %>
          <.action_item id="move-button" icon="hero-arrows-right-left" event="open_move">
            {gettext("Move to…")}
          </.action_item>
        <% end %>
        <.action_item id="history-button" icon="hero-clock" event="open_history">
          {gettext("History…")}
        </.action_item>
        <div class="my-1 h-px bg-(--color-border)"></div>
        <p class="px-2.5 pt-1 pb-0.5 font-mono text-[10.5px] uppercase tracking-wider text-base-content/65">
          {gettext("Export as")}
        </p>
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
        <div :if={@link_access_source} class="my-1 h-px bg-(--color-border)"></div>
        <button
          :if={@link_access_source}
          id="leave-link-access"
          type="button"
          role="menuitem"
          phx-click={hide_actions() |> JS.push("leave_link_access")}
          data-confirm={
            gettext(
              "You will no longer have access to “%{title}” and its sub-documents through the link. Opening the link again brings it back.",
              title: @link_access_source.title || gettext("Untitled")
            )
          }
          class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
        >
          <.icon
            name="hero-arrow-right-start-on-rectangle"
            class="size-4 shrink-0 text-base-content/70"
          />
          {gettext("Leave the access by link")}
        </button>
        <div :if={@can_share?} class="my-1 h-px bg-(--color-border)"></div>
        <button
          :if={@can_share?}
          id="trash-button"
          type="button"
          role="menuitem"
          phx-click={hide_actions() |> JS.push("trash_document")}
          data-confirm={gettext("Put this document and its sub-documents in the trash?")}
          class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] text-error transition-colors hover:bg-error/10 focus-visible:bg-error/10 focus-visible:outline-none"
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
        <div class="h-4 w-3/4 rounded-[2px] bg-base-300"></div>
        <div class="h-4 w-full rounded-[2px] bg-base-300"></div>
        <div class="h-4 w-5/6 rounded-[2px] bg-base-300"></div>
        <div class="h-4 w-2/5 rounded-[2px] bg-base-300"></div>
        <div class="mt-4 h-4 w-11/12 rounded-[2px] bg-base-300"></div>
        <div class="h-4 w-2/3 rounded-[2px] bg-base-300"></div>
      </div>
      <div data-editor hidden></div>
      <%!-- Bottom toast shown only for offline / server-down states where a
           longer message helps; healthy & syncing states live in the header
           sync pill (see assets/js/blocknote/sync_status.js). --%>
      <div
        data-sync-status
        data-state="hidden"
        role="status"
        aria-live="polite"
        class={[
          "group pointer-events-none fixed bottom-5 left-1/2 z-30 -translate-x-1/2",
          "flex max-w-[calc(100vw-2rem)] items-center gap-2 rounded-[3px] border border-(--color-border-strong) px-3.5 py-2",
          "font-mono text-xs font-medium shadow-pop",
          "bg-base-100 text-base-content transition duration-200 ease-out",
          "data-[state=hidden]:translate-y-3 data-[state=hidden]:opacity-0",
          "data-[state=offline]:border-warning data-[state=offline]:bg-warning data-[state=offline]:text-warning-content",
          "data-[state=server-down]:border-error data-[state=server-down]:bg-error data-[state=server-down]:text-error-content"
        ]}
      >
        <span class="hidden items-center gap-2 group-data-[state=offline]:inline-flex">
          <.icon name="hero-signal-slash" class="size-4 shrink-0" />
          {gettext("Offline — your edits are kept on this device")}
        </span>
        <span class="hidden items-center gap-2 group-data-[state=server-down]:inline-flex">
          <.icon name="hero-exclamation-triangle" class="size-4 shrink-0" />
          {gettext("The server does not answer, trying again soon")}
        </span>
      </div>
    </div>
    """
  end

  attr :document, :any, required: true
  attr :format, :string, required: true
  attr :icon, :string, required: true
  slot :inner_block, required: true

  defp export_link(assigns) do
    ~H"""
    <a
      id={"export-#{@format}"}
      href={~p"/documents/#{@document.id}/export/#{@format}"}
      download
      role="menuitem"
      class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] no-underline transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0 text-base-content/70" />
      {render_slot(@inner_block)}
    </a>
    """
  end

  attr :format, :string, required: true
  attr :icon, :string, required: true
  slot :inner_block, required: true

  defp export_item(assigns) do
    ~H"""
    <button
      id={"export-#{@format}"}
      type="button"
      role="menuitem"
      phx-click={hide_actions() |> JS.push("export", value: %{format: @format})}
      class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0 text-base-content/70" />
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
      class="flex w-full cursor-pointer items-center gap-2.5 rounded-[3px] px-2.5 py-1.5 text-left text-[13px] transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
    >
      <.icon name={@icon} class="size-4 shrink-0 text-base-content/70" />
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
