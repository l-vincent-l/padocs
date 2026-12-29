defmodule PadocsWeb.DocumentLive do
  use PadocsWeb, :live_view

  alias Padocs.Accounts
  alias Padocs.Document
  alias Padocs.Files
  alias Padocs.Document.{Archive, Policy, YPersistence}
  alias PadocsWeb.DocumentLive.{HeaderComponents, PanelComponents, SidebarComponents}
  alias PadocsWeb.Presence

  # How many documents the menu lists among those opened last
  @recent 15
  # and among the user's own or those shared with them, at first and for each
  # "Show more"
  @scope_page 50

  # The entries of an archive read at most, beyond its documents and images
  @max_archive_entries 20_000

  # Bounded retries if reloading a renamed document hits a transient DB pool rejection
  @max_rename_reload_retries 3
  @rename_reload_retry_ms 200

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} full_width sidebar>
      <link phx-track-static rel="stylesheet" href={~p"/assets/js/blocknote.css"} />
      <%!-- On large screens, the rail stays visible while the sidebar folds
           and resizes (see the .Sidebar hook): its width is --sidebar-width --%>
      <div
        id="app-drawer"
        phx-hook=".Sidebar"
        class="group/drawer drawer lg:drawer-open min-h-dvh [--sidebar-width:15.25rem]"
      >
        <input id="sidebar-drawer" type="checkbox" class="drawer-toggle" phx-update="ignore" />

        <%!-- Main shell: top chrome bar + framed/full document surface --%>
        <div class={[
          "drawer-content flex min-w-0 flex-col bg-(--color-chrome) transition-[padding] duration-200 ease-out",
          @history_open? && "lg:pr-80"
        ]}>
          <header
            id="document-top-bar"
            phx-hook=".SearchShortcut"
            class="sticky top-0 z-20 flex h-12 shrink-0 items-center justify-between gap-2 border-b border-(--color-border) bg-(--color-chrome) px-2.5 sm:px-3.5"
          >
            <div class="flex min-w-0 flex-1 items-center gap-1.5">
              <label
                id="sidebar-open"
                for="sidebar-drawer"
                aria-label={gettext("Open the menu")}
                class="drawer-button inline-flex size-7 shrink-0 cursor-pointer items-center justify-center rounded-[3px] text-base-content/70 transition-colors hover:bg-base-300 hover:text-base-content lg:hidden"
              >
                <.icon name="sidebar" class="size-4" />
              </label>
              <HeaderComponents.breadcrumb
                :if={@document}
                document={@document}
                ancestors={@ancestors}
                documents={@documents}
                children={SidebarComponents.children(@documents)}
                can_edit?={@can_edit?}
              />
            </div>

            <div class="flex shrink-0 items-center gap-2">
              <%!-- Quick search on mobile when the drawer is closed --%>
              <button
                id="search-button-collapsed"
                type="button"
                phx-click="open_search"
                aria-label={gettext("Search")}
                aria-keyshortcuts="Control+K Meta+K"
                title={gettext("Search (Ctrl+K)")}
                class="inline-flex size-7 shrink-0 cursor-pointer items-center justify-center rounded-[3px] text-base-content/70 transition-colors hover:bg-base-300 hover:text-base-content lg:hidden"
              >
                <.icon name="hero-magnifying-glass" class="size-4" />
              </button>

              <HeaderComponents.sync_indicator
                :if={@document}
                last_update={@last_update}
              />

              <%!-- People who have this document open --%>
              <ul
                id="viewers"
                class="hidden -space-x-1 sm:flex"
                phx-update="stream"
                title={gettext("Active viewers")}
              >
                <li
                  :for={{id, viewer} <- @streams.viewers}
                  id={id}
                  title={viewer.email}
                  class={[
                    "flex size-6 items-center justify-center rounded-[3px] border font-mono text-[10.5px] font-medium uppercase",
                    "transition-transform duration-150 hover:z-10 hover:-translate-y-0.5",
                    if(viewer.id == @current_user.id,
                      do: "z-[2] border-base-content bg-base-content text-base-100",
                      else: "border-(--color-border-strong) bg-base-100 text-base-content"
                    )
                  ]}
                >
                  {String.first(to_string(viewer.email))}
                </li>
              </ul>

              <button
                :if={@document && @can_share?}
                id="share-button"
                type="button"
                aria-haspopup="dialog"
                phx-click="toggle_share"
                title={gettext("Share")}
                class="inline-flex h-7 cursor-pointer items-center justify-center gap-1.5 rounded-[3px] bg-primary px-2 text-xs font-medium text-primary-content transition-opacity hover:opacity-90 sm:px-2.5"
              >
                <.icon name="hero-user-plus" class="size-3.5 sm:hidden" />
                <span class="hidden sm:inline">{gettext("Share")}</span>
                <span class="sr-only sm:hidden">{gettext("Share")}</span>
              </button>

              <HeaderComponents.document_actions
                :if={@document}
                document={@document}
                can_share?={@can_share?}
              />
            </div>
          </header>
          <script :type={Phoenix.LiveView.ColocatedHook} name=".SearchShortcut">
            // Ctrl+K (Cmd+K on a Mac) opens the search modal from anywhere in
            // the document: the editor, a field, the menu. When the modal is
            // already open, the shortcut puts the focus back in its field;
            // another modal (sharing, moving…) keeps it. Listened for in the
            // capture phase, so that the editor does not take the shortcut
            // for a link first.
            export default {
              mounted() {
                this.onKey = e => {
                  if (!(e.ctrlKey || e.metaKey) || e.altKey || e.shiftKey) return
                  if (e.key.toLowerCase() !== "k") return
                  const field = document.getElementById("search-modal-query")
                  if (!field && document.querySelector(".modal-open")) return
                  e.preventDefault()
                  e.stopPropagation()
                  if (field) {
                    field.focus()
                    field.select()
                  } else {
                    this.pushEvent("open_search", {})
                  }
                }
                window.addEventListener("keydown", this.onKey, true)
              },
              destroyed() {
                window.removeEventListener("keydown", this.onKey, true)
              }
            }
          </script>

          <div class="doc-stage flex flex-1 flex-col">
            <div class="doc-sheet flex flex-1 flex-col">
              <div class="document-header mr-auto ml-(--reading-margin) w-full max-w-(--reading-width) px-4 pt-6 sm:px-[54px] sm:pt-10">
                <.form
                  for={@title_form}
                  id="title-form"
                  phx-change="update_title"
                  phx-submit="update_title"
                >
                  <textarea
                    id="document-title"
                    name="title"
                    rows="1"
                    placeholder={gettext("Untitled")}
                    phx-debounce="300"
                    phx-hook=".TitleField"
                    autocomplete="off"
                    spellcheck="false"
                    readonly={!@can_edit?}
                    class="block w-full resize-none overflow-hidden bg-transparent text-[26px] font-semibold leading-tight tracking-tight text-pretty text-(--color-document) outline-none placeholder:text-base-content/40 sm:text-[34px]"
                  >{@title_form[:title].value}</textarea>
                  <script :type={Phoenix.LiveView.ColocatedHook} name=".TitleField">
                    // The title wraps instead of clipping sideways, but stays a
                    // single line of text: the field grows with its content,
                    // Enter saves the title as it did with an <input>, and line
                    // breaks (pasted text) become spaces. The height is set
                    // again after each LiveView patch, which removes the style
                    // set here, and when the field's width changes.
                    export default {
                      mounted() {
                        this.width = 0
                        this.el.addEventListener("keydown", e => {
                          if (e.key !== "Enter" || e.isComposing) return
                          e.preventDefault()
                          this.el.form.requestSubmit()
                        })
                        this.el.addEventListener("input", () => {
                          const value = this.el.value
                          const flat = value.replace(/[ \t]*[\r\n]+[ \t]*/g, " ")
                          if (flat !== value) {
                            const end = this.el.selectionEnd - (value.length - flat.length)
                            this.el.value = flat
                            this.el.setSelectionRange(end, end)
                          }
                          this.resize()
                        })
                        this.observer = new ResizeObserver(([entry]) => {
                          const width = entry.contentRect.width
                          if (width === this.width) return
                          this.width = width
                          this.resize()
                        })
                        this.observer.observe(this.el)
                        this.resize()
                      },
                      updated() {
                        this.resize()
                      },
                      destroyed() {
                        this.observer.disconnect()
                      },
                      resize() {
                        this.el.style.height = "auto"
                        this.el.style.height = `${this.el.scrollHeight}px`
                      }
                    }
                  </script>
                </.form>
                <div class={[
                  "mt-3 flex flex-wrap items-center gap-1.5",
                  (@tag_count == 0 and !@can_edit?) && "hidden"
                ]}>
                  <HeaderComponents.tags
                    tags={@streams.tags}
                    tag_count={@tag_count}
                    can_edit?={@can_edit?}
                    adding_tag?={@adding_tag?}
                    form={@tag_form}
                    suggestions={@tag_suggestions}
                  />
                </div>
                <.live_component
                  :if={@search_open?}
                  module={PadocsWeb.SearchModal}
                  id="search-modal"
                  user={@current_user}
                  initial_tag={@search_tag}
                  initial_scope={@search_scope}
                />
                <PanelComponents.move_panel
                  :if={@moving?}
                  document={@document}
                  destinations={@move_destinations}
                  can_move_to_root?={
                    @document.parent_id != nil and @document.owner_id == @current_user.id
                  }
                />
                <PanelComponents.share_panel
                  :if={@sharing?}
                  form={@share_form}
                  members={@streams.members}
                  inherited={@inherited_accesses}
                  current_user_id={@current_user.id}
                  public_token={@public_token}
                />
                <PanelComponents.history_panel :if={@history_open?} versions={@streams.versions} />
                <hr class="mt-4 mb-2 border-t border-(--color-border)" />
              </div>
              <PanelComponents.version_banner
                :if={@viewed_version}
                version={@viewed_version}
                can_edit?={@can_edit?}
              />
              <HeaderComponents.editor_pane
                document={@document}
                current_user={@current_user}
                can_edit?={@can_edit?}
              />
            </div>
          </div>
        </div>

        <SidebarComponents.sidebar_drawer
          current_user={@current_user}
          document={@document}
          ancestors={@ancestors}
          sidebar_scope={@sidebar_scope}
          recent_ids={@recent_ids}
          scope_ids={@scope_ids}
          scope_more?={@scope_more?}
          documents={@documents}
          children={SidebarComponents.children(@documents)}
          loaded={@loaded}
          expanded={@expanded}
          active_empty?={@body_empty?}
          deleting={@deleting}
          trash={@trash}
          can_edit?={@can_edit?}
        />
        <script :type={Phoenix.LiveView.ColocatedHook} name=".Sidebar">
          // Folds the sidebar while keeping the left rail visible (toggle
          // button, clicking the active rail icon, or Ctrl+\) and resizes it
          // on large screens, keeping the choice in this browser. Also closes
          // the mobile drawer after picking a document.
          const KEY = "padocs:sidebar"
          const MIN = 192
          const MAX = 480
          const DEFAULT = 244

          export default {
            mounted() {
              const saved = this.load()
              this.width = this.clamp(Number(saved.width) || DEFAULT)
              this.collapsed = saved.collapsed === true
              this.handle = this.el.querySelector("[data-sidebar-resize]")
              this.drawerCheckbox = document.getElementById("sidebar-drawer")
              this.apply()
              requestAnimationFrame(() => this.js().setAttribute(this.el, "data-ready", ""))
              this.handleEvent("close_mobile_drawer", () => {
                if (this.drawerCheckbox) this.drawerCheckbox.checked = false
              })

              this.el.addEventListener("click", e => {
                const mobile = window.matchMedia("(max-width: 1023px)").matches
                const railScope = e.target.closest("[data-rail-scope]")
                if (e.target.closest("[data-sidebar-toggle]")) this.toggle()
                else if (railScope) {
                  if (railScope.getAttribute("aria-current") === "true") {
                    if (mobile && this.drawerCheckbox) this.drawerCheckbox.checked = false
                    else this.toggle()
                  } else if (!mobile) {
                    this.open()
                  }
                } else if (e.target.closest("[data-sidebar-open]")) {
                  e.target.closest("[popover]")?.hidePopover()
                  this.open()
                } else if (e.target.closest("[data-drawer-close]") && this.drawerCheckbox)
                  this.drawerCheckbox.checked = false
              })
              this.onKey = e => {
                if ((e.ctrlKey || e.metaKey) && e.key === "\\") {
                  e.preventDefault()
                  if (window.matchMedia("(max-width: 1023px)").matches && this.drawerCheckbox)
                    this.drawerCheckbox.checked = !this.drawerCheckbox.checked
                  else this.toggle()
                }
              }
              window.addEventListener("keydown", this.onKey)

              this.handle.addEventListener("pointerdown", e => this.resize(e))
              this.handle.addEventListener("dblclick", () => this.setWidth(DEFAULT))
              this.handle.addEventListener("keydown", e => {
                const step = e.shiftKey ? 64 : 16
                const width = {
                  ArrowLeft: this.width - step,
                  ArrowRight: this.width + step,
                  Home: MIN,
                  End: MAX
                }[e.key]
                if (width === undefined) return
                e.preventDefault()
                this.setWidth(width)
              })
            },
            destroyed() {
              window.removeEventListener("keydown", this.onKey)
            },
            resize(e) {
              if (e.button !== 0) return
              e.preventDefault()
              const {clientX: startX, pointerId} = e
              const startWidth = this.width
              this.handle.setPointerCapture(pointerId)
              this.js().setAttribute(this.el, "data-resizing", "")
              const move = e => {
                this.width = this.clamp(startWidth + e.clientX - startX)
                this.apply()
              }
              const end = () => {
                this.handle.removeEventListener("pointermove", move)
                this.handle.removeEventListener("pointerup", end)
                this.handle.removeEventListener("pointercancel", end)
                this.js().removeAttribute(this.el, "data-resizing")
                this.save()
              }
              this.handle.addEventListener("pointermove", move)
              this.handle.addEventListener("pointerup", end)
              this.handle.addEventListener("pointercancel", end)
            },
            setWidth(width) {
              this.width = this.clamp(width)
              this.apply()
              this.save()
            },
            open() {
              if (window.matchMedia("(max-width: 1023px)").matches) {
                if (this.drawerCheckbox) this.drawerCheckbox.checked = true
                return
              }
              if (!this.collapsed) return
              this.collapsed = false
              this.apply()
              this.save()
            },
            toggle() {
              this.collapsed = !this.collapsed
              this.apply()
              this.save()
              if (this.collapsed && document.getElementById("sidebar")?.contains(document.activeElement)) {
                document.getElementById("sidebar-toggle")?.focus()
              }
            },
            apply() {
              const js = this.js()
              js.setAttribute(this.el, "style", `--sidebar-width: ${this.width}px`)
              if (this.collapsed) js.setAttribute(this.el, "data-collapsed", "")
              else js.removeAttribute(this.el, "data-collapsed")
              js.setAttribute(this.handle, "aria-valuenow", String(this.width))
              for (const button of this.el.querySelectorAll("[data-sidebar-toggle]"))
                js.setAttribute(button, "aria-expanded", String(!this.collapsed))
            },
            clamp(width) {
              return Math.round(Math.min(MAX, Math.max(MIN, width)))
            },
            load() {
              try {
                return JSON.parse(localStorage.getItem(KEY)) || {}
              } catch {
                return {}
              }
            },
            save() {
              try {
                localStorage.setItem(KEY, JSON.stringify({width: this.width, collapsed: this.collapsed}))
              } catch {}
            }
          }
        </script>
      </div>
    </Layouts.app>
    """
  end

  # The trash, read again when the sidebar lists it.
  defp reload_trash(%{assigns: %{sidebar_scope: :trash}} = socket),
    do: assign(socket, trash: Document.list_trash(socket.assigns.current_user))

  defp reload_trash(socket), do: assign(socket, trash: [])

  # The last updated of the user's own documents, or of those shared with
  # them, `scope_limit` at most, when the sidebar lists them.
  defp load_scope(%{assigns: %{sidebar_scope: scope}} = socket) when scope in [:own, :shared] do
    %{current_user: user, scope_limit: limit} = socket.assigns

    documents =
      if scope == :own,
        do: Document.list_own_documents(user, limit + 1),
        else: Document.list_shared_documents(user, limit + 1)

    {shown, more} = Enum.split(documents, limit)

    socket
    |> put_documents(shown)
    |> assign(scope_ids: Enum.map(shown, & &1.id), scope_more?: more != [])
  end

  defp load_scope(socket), do: assign(socket, scope_ids: [], scope_more?: false)

  # Lists `documents` in the sidebar, in place of the same ones listed, which
  # keep whether they have sub-documents if those do not tell.
  defp put_documents(socket, documents) do
    update(socket, :documents, fn listed ->
      Enum.reduce(documents, listed, fn document, listed ->
        Map.update(listed, document.id, document, fn
          old when is_nil(document.has_children) -> %{document | has_children: old.has_children}
          _old -> document
        end)
      end)
    end)
  end

  # Lists the sub-documents of `parents` in the sidebar, of those not listed
  # yet: the sidebar shows those of the open document, of its ancestors, and
  # of those unfolded.
  defp load_children(socket, parents) do
    %{loaded: loaded, current_user: user} = socket.assigns
    parents = Enum.reject(parents, &MapSet.member?(loaded, &1.id))

    socket
    |> put_documents(Document.list_children(user, parents))
    |> assign(loaded: MapSet.union(loaded, MapSet.new(parents, & &1.id)))
  end

  # Lists again all that the sidebar shows, e.g. a document restored.
  defp reload_sidebar(socket) do
    %{current_user: user, documents: documents, loaded: loaded} = socket.assigns
    recent = Document.list_recent_documents(user, @recent)
    path = if doc = socket.assigns.document, do: [doc | socket.assigns.ancestors], else: []
    parents = for id <- loaded, parent = documents[id], do: parent

    socket
    |> assign(
      documents: Map.new(recent, &{&1.id, &1}),
      loaded: MapSet.new(),
      recent_ids: Enum.map(recent, & &1.id)
    )
    |> put_documents(path)
    |> load_children(parents)
    |> load_scope()
  end

  def mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Padocs.PubSub, Document.user_topic(socket.assigns.current_user.id))
    end

    recent = Document.list_recent_documents(socket.assigns.current_user, @recent)

    {:ok,
     socket
     |> assign(
       document: nil,
       can_edit?: false,
       can_share?: false,
       sharing?: false,
       moving?: false,
       move_destinations: [],
       inherited_accesses: [],
       public_token: nil,
       search_open?: false,
       search_tag: nil,
       search_scope: nil,
       share_form: nil,
       history_open?: false,
       # the versions listed, by id, and the one shown in place of the editor
       versions: %{},
       viewed_version: nil,
       # The sidebar's documents, by id: a map rather than a stream, to show
       # them as trees (see document_items/1). Only those it shows, not all
       # those the user can read (thousands, maybe): the recent ones, the
       # page of the scope listed, the open document's ancestors and the
       # sub-documents of those unfolded (see load_children/2), whose ids are
       # in `loaded`. And the documents unfolded.
       documents: Map.new(recent, &{&1.id, &1}),
       loaded: MapSet.new(),
       # the ids of the documents opened last, the last first (see recent/2)
       # what the sidebar lists (see sidebar_documents/1): for their own or
       # those shared with them, the ids of the last updated, `scope_limit`
       # at most, and whether there are more; the trash, read when listed
       sidebar_scope: :tree,
       scope_ids: [],
       scope_limit: @scope_page,
       scope_more?: false,
       trash: [],
       recent_ids: Enum.map(recent, & &1.id),
       expanded: MapSet.new(),
       ancestors: [],
       # whether the open document's body is empty (told by its editor), and
       # the empty documents left, deleted a few seconds later (see YPersistence)
       body_empty?: false,
       deleting: MapSet.new(),
       deleting_tokens: %{},
       # the archive being imported: the id and the parent's of each of its
       # documents not created yet, by key (see "import_archive_plan")
       archive_plan: %{}
     )
     |> stream(:viewers, [])
     |> stream(:members, [])
     |> stream(:versions, [])}
  end

  # /documents opens the document the user opened last, else the one they
  # updated last, else a new one (deleted if left empty, see YPersistence).
  # ?search=trash (e.g. the link of the message after putting a document in
  # the trash) goes along, to open the trash there.
  def handle_params(params, _uri, %{assigns: %{live_action: :index}} = socket) do
    user = socket.assigns.current_user

    document =
      with nil <- Document.last_opened(user) do
        {:ok, document} = Document.create_document(user)
        document
      end

    query = Map.take(params, ["search"])
    {:noreply, push_patch(socket, to: ~p"/documents/#{document.id}?#{query}", replace: true)}
  end

  # The trash, in the search modal. The address keeps its parameter while it
  # is open (a reload opens it again), and loses it when it closes.
  def handle_params(%{"id" => id, "search" => "trash"}, _uri, socket) do
    socket = apply_document_param(socket, id)

    if socket.assigns.document && socket.assigns.document.id == id do
      {:noreply, assign(socket, search_open?: true, search_tag: nil, search_scope: :trash)}
    else
      {:noreply, socket}
    end
  end

  # Going from one document to another is a live patch: the same process
  # leaves the previous document and opens the next one. Patching to the
  # document already open still closes the search modal (e.g. clicking the
  # current document in the search results).
  def handle_params(%{"id" => id}, _uri, socket) do
    {:noreply, apply_document_param(socket, id)}
  end

  defp apply_document_param(%{assigns: %{document: %{id: id}}} = socket, id) do
    if socket.assigns.search_open?,
      do: socket |> close_search() |> reload_trash(),
      else: socket
  end

  defp apply_document_param(socket, id) do
    case Document.get_document(socket.assigns.current_user, id) do
      {:ok, document} ->
        socket |> leave_document() |> open_document(document)

      {:error, _} ->
        socket
        |> put_flash(:error, gettext("Document not found"))
        |> push_navigate(to: ~p"/documents")
    end
  end

  defp open_document(socket, document) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Padocs.PubSub, YPersistence.topic(document.id))
      Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(document.id))

      user = socket.assigns.current_user
      Document.opened(user, document)
      Presence.subscribe(viewers_topic(document.id))
      Presence.track_user(viewers_topic(document.id), user.id, %{id: user.id, email: user.email})
    end

    # its parents, unfolded in the sidebar, where it shows in their tree
    ancestors = Document.list_ancestors(socket.assigns.current_user, document)

    socket =
      if socket.assigns.search_open?,
        do: socket |> close_search() |> reload_trash(),
        else: close_search(socket)

    socket =
      if socket.assigns.document != nil,
        do: push_event(socket, "close_mobile_drawer", %{}),
        else: socket

    socket
    |> update(:deleting, &MapSet.delete(&1, document.id))
    |> update(:deleting_tokens, &Map.delete(&1, document.id))
    |> assign(
      sidebar_scope: :tree,
      scope_ids: [],
      scope_more?: false,
      trash: [],
      ancestors: ancestors,
      expanded:
        socket.assigns.expanded
        |> MapSet.union(MapSet.new(ancestors, & &1.id))
        |> MapSet.put(document.id),
      document: document,
      recent_ids:
        Enum.take([document.id | List.delete(socket.assigns.recent_ids, document.id)], @recent),
      can_edit?: Policy.can?(document.role, :write),
      can_share?: Policy.can?(document.role, :share),
      sharing?: false,
      moving?: false,
      move_destinations: [],
      history_open?: false,
      versions: %{},
      viewed_version: nil,
      page_title: document.title || gettext("Untitled"),
      last_update: document.updated_at,
      title_form: to_form(%{"title" => document.title})
    )
    |> put_documents([document | ancestors])
    |> load_children([document | ancestors])
    |> close_tag_form()
    |> put_tags(Document.list_tags(document.id))
    |> stream(:viewers, if(connected?(socket), do: viewers(document.id), else: []), reset: true)
  end

  defp put_tags(socket, tags) do
    socket
    |> assign(tag_count: length(tags))
    |> stream(:tags, tags, reset: true)
  end

  defp close_tag_form(socket) do
    assign(socket, adding_tag?: false, tag_form: to_form(%{"label" => ""}), tag_suggestions: [])
  end

  defp open_search(socket, tag), do: assign(socket, search_open?: true, search_tag: tag)

  defp close_search(socket),
    do: assign(socket, search_open?: false, search_tag: nil, search_scope: nil)

  # Lists the versions of the open document, each with whether it is the
  # first of its day (the list being the last first) and the last of all.
  defp open_history(socket) do
    %{document: document, current_user: user} = socket.assigns

    case Document.list_versions(user, document.id) do
      {:ok, versions} ->
        versions =
          versions
          |> Enum.with_index()
          |> Enum.map_reduce(nil, fn {version, index}, previous_day ->
            day = DateTime.to_date(version.ended_at)
            {Map.merge(version, %{first_of_day?: day != previous_day, last?: index == 0}), day}
          end)
          |> elem(0)

        socket
        |> assign(history_open?: true, versions: Map.new(versions, &{&1.id, &1}))
        |> stream(:versions, versions, reset: true)

      {:error, _} ->
        put_flash(socket, :error, gettext("You can no longer read this document"))
    end
  end

  defp hide_version(%{assigns: %{viewed_version: nil}} = socket), do: socket

  defp hide_version(socket) do
    socket |> assign(viewed_version: nil) |> push_event("hide_version", %{})
  end

  defp leave_document(%{assigns: %{document: nil}} = socket), do: socket

  defp leave_document(socket) do
    document_id = socket.assigns.document.id
    socket = socket |> mark_deleting() |> assign(body_empty?: false)

    if connected?(socket) do
      Phoenix.PubSub.unsubscribe(Padocs.PubSub, YPersistence.topic(document_id))
      Phoenix.PubSub.unsubscribe(Padocs.PubSub, Document.members_topic(document_id))
      Presence.unsubscribe(viewers_topic(document_id))
      Presence.untrack_user(viewers_topic(document_id), socket.assigns.current_user.id)
    end

    socket
  end

  # The open document, left empty: YPersistence deletes it once no one has it
  # open, a few seconds later. Unless other people still have it open, the
  # sidebar shows it going until :document_deleted, or for 15 s at most.
  defp mark_deleting(socket) do
    %{document: document, body_empty?: empty?, current_user: user} = socket.assigns

    alone? =
      not connected?(socket) or Enum.all?(viewers(document.id), &(&1.id == user.id))

    if empty? and blank?(document.title) and alone? and not Document.has_children?(document.id) do
      token = make_ref()
      Process.send_after(self(), {:forget_deleting, document.id, token}, :timer.seconds(15))

      socket
      |> update(:deleting, &MapSet.put(&1, document.id))
      |> update(:deleting_tokens, &Map.put(&1, document.id, token))
    else
      socket
    end
  end

  defp blank?(title), do: is_nil(title) or String.trim(title) == ""

  def handle_info({:forget_deleting, document_id, token}, socket) do
    if Map.get(socket.assigns.deleting_tokens, document_id) == token do
      {:noreply,
       socket
       |> update(:deleting, &MapSet.delete(&1, document_id))
       |> update(:deleting_tokens, &Map.delete(&1, document_id))}
    else
      {:noreply, socket}
    end
  end

  def handle_info(
        {:document_updated, document_id, at, title},
        %{assigns: %{document: %{id: document_id} = document}} = socket
      ) do
    updated_at = latest_time(document.updated_at, at)

    {:noreply,
     socket
     |> assign(last_update: latest_time(socket.assigns.last_update, at))
     |> put_saved_title(title, updated_at)}
  end

  def handle_info({:document_updated, _document_id, _at, _title}, socket), do: {:noreply, socket}

  # Renamed on another page (or this one, then already shown). Re-read the
  # committed document as the single source of truth so delayed renames and
  # automatic dated titles on body saves can never overwrite each other out of
  # order. The input keeps what this user is typing when focused.
  def handle_info(
        {:document_renamed, document_id, _title, at},
        %{assigns: %{document: %{id: document_id}}} = socket
      ) do
    {:noreply, reload_renamed_document(socket, document_id, at, @max_rename_reload_retries)}
  end

  def handle_info({:document_renamed, _document_id, _title, _at}, socket), do: {:noreply, socket}

  def handle_info(
        {:reload_renamed_document, document_id, at, retries_left},
        %{assigns: %{document: %{id: document_id}}} = socket
      ) do
    {:noreply, reload_renamed_document(socket, document_id, at, retries_left)}
  end

  def handle_info({:reload_renamed_document, _document_id, _at, _retries_left}, socket),
    do: {:noreply, socket}

  # Tags added or removed, on this page or another.
  def handle_info(
        {:document_tags_changed, document_id},
        %{assigns: %{document: %{id: document_id}}} = socket
      ) do
    {:noreply, put_tags(socket, Document.list_tags(document_id))}
  end

  def handle_info({:document_tags_changed, _document_id}, socket), do: {:noreply, socket}

  # A document put in the trash, or an empty one left and deleted (see
  # YPersistence): the latter is open nowhere, so an open one went to the
  # trash, on this page (which said so) or another.
  def handle_info({:document_deleted, document_id}, socket) do
    socket =
      socket
      |> update(:documents, &Map.delete(&1, document_id))
      |> update(:deleting, &MapSet.delete(&1, document_id))
      |> update(:deleting_tokens, &Map.delete(&1, document_id))
      |> reload_trash()

    if match?(%{id: ^document_id}, socket.assigns.document) do
      socket =
        if Phoenix.Flash.get(socket.assigns.flash, :info),
          do: socket,
          else: put_flash(socket, :info, gettext("This document was put in the trash"))

      {:noreply, push_navigate(socket, to: ~p"/documents")}
    else
      {:noreply, socket}
    end
  end

  # A document restored from the trash (see SearchModal): the sidebar may show
  # it again.
  def handle_info({:document_restored, message}, socket) do
    {:noreply, apply_document_restored(socket, message)}
  end

  # Sub-documents ordered or moved, on this page or another: the sidebar shows
  # those it lists in their new order.
  def handle_info({:children_reordered, _parent_id, ids}, socket) do
    positions = ids |> Enum.with_index() |> Map.new()

    {:noreply,
     update(socket, :documents, fn documents ->
       Map.new(documents, fn {id, document} ->
         case positions do
           %{^id => position} -> {id, %{document | position: position}}
           _ -> {id, document}
         end
       end)
     end)}
  end

  # Moved on this page or another: the sidebar shows it under its new parent,
  # and the breadcrumb follows if the open document is among those moved.
  def handle_info({:document_moved, document_id, parent_id}, socket),
    do: {:noreply, put_moved(socket, document_id, parent_id)}

  # The roles of the open document read again by its DocServer, as it was put
  # in the trash (the page leaves it on :document_deleted) or restored.
  def handle_info({:access_reloaded, _document_id}, socket), do: {:noreply, socket}

  # The public link changed on another page of its owner.
  def handle_info({:public_link_changed, document_id, token}, socket) do
    if socket.assigns.document.id == document_id,
      do: {:noreply, assign(socket, public_token: token)},
      else: {:noreply, socket}
  end

  # The user's role on the open document changed: the page is opened again
  # with it, the editor along (its channel already applies it, see
  # YDocRoomChannel). Without access, back to the list.
  def handle_info({:member_changed, document_id, user_id, role}, socket) do
    %{document: document, current_user: user} = socket.assigns

    cond do
      document.id != document_id or user.id != user_id ->
        {:noreply, socket}

      is_nil(role) ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("Your access to this document was removed"))
         |> push_navigate(to: ~p"/documents")}

      true ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Your rights on this document changed"))
         |> push_navigate(to: ~p"/documents/#{document.id}")}
    end
  end

  # May still arrive for a document just left: the viewers of the open one are
  # listed again.
  def handle_info({Presence, {event, _user}}, socket) when event in [:join, :leave] do
    {:noreply, stream(socket, :viewers, viewers(socket.assigns.document.id), reset: true)}
  end

  defp apply_document_restored(socket, message) do
    socket
    |> reload_sidebar()
    |> reload_trash()
    |> put_flash(:info, message)
  end

  # Shows the title given by the save to an untitled document. A title being
  # typed is kept: the saved one may predate it.
  defp put_saved_title(socket, title, updated_at) do
    shown = socket.assigns.title_form[:title].value

    if (shown == nil or String.trim(shown) == "") and title != socket.assigns.document.title do
      put_title(socket, %{socket.assigns.document | title: title, updated_at: updated_at})
    else
      assign(socket, document: %{socket.assigns.document | updated_at: updated_at})
    end
  end

  defp viewers_topic(document_id), do: "viewers:#{document_id}"

  # A user with several open tabs only appears once.
  defp viewers(document_id) do
    document_id
    |> viewers_topic()
    |> Presence.list_users()
    |> Enum.map(fn %{metas: [meta | _]} -> meta end)
    |> Enum.sort_by(& &1.email)
  end

  # Told by the editor when the open document's body becomes empty or not.
  def handle_event("body_emptiness", %{"id" => id, "empty" => empty}, socket) do
    if socket.assigns.document.id == id and is_boolean(empty),
      do: {:noreply, assign(socket, body_empty?: empty)},
      else: {:noreply, socket}
  end

  def handle_event("new_document", _params, socket) do
    {:ok, document} = Document.create_document(socket.assigns.current_user)

    {:noreply,
     socket
     |> list_new_document(%{document | role: :owner})
     |> push_patch(to: ~p"/documents/#{document.id}")}
  end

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
       |> list_new_document(%{document | role: :owner})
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
    {planned, plan} = Map.pop(socket.assigns.archive_plan, key)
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
      {:reply, %{id: document.id}, list_new_document(socket, %{document | role: :owner})}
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

    case params["root_id"] &&
           Document.get_document(socket.assigns.current_user, params["root_id"]) do
      {:ok, root} -> {:noreply, push_patch(socket, to: ~p"/documents/#{root.id}")}
      _ -> {:noreply, socket}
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

  def handle_event(
        "resolve_users",
        %{"ids" => ids},
        %{assigns: %{document: %{id: document_id}}} = socket
      )
      when is_list(ids) do
    allowed_ids =
      case Document.access_rights(document_id) do
        {:ok, roles} ->
          ids
          |> Enum.take(100)
          |> Enum.filter(&Map.has_key?(roles, &1))

        :error ->
          []
      end

    users =
      for user <- Accounts.list_users_by_ids(allowed_ids) do
        %{id: user.id, username: to_string(user.email), avatarUrl: ""}
      end

    {:reply, %{users: users}, socket}
  end

  def handle_event("resolve_users", _params, socket), do: {:reply, %{users: []}, socket}

  # Suggests the tags of the documents the user can read, not already here.
  def handle_event("open_tag_form", _params, %{assigns: %{can_edit?: true}} = socket) do
    %{document: document, current_user: user} = socket.assigns
    here = MapSet.new(Document.list_tags(document.id), & &1.id)

    suggestions =
      for tag <- Document.visible_tags(user), tag.id not in here, do: tag.label

    {:noreply, assign(socket, adding_tag?: true, tag_suggestions: suggestions)}
  end

  def handle_event("open_tag_form", _params, socket), do: {:noreply, socket}

  def handle_event("close_tag_form", _params, socket), do: {:noreply, close_tag_form(socket)}

  # The list is updated by the broadcast (see handle_info/2). The field is
  # closed: LiveView would not empty it while it has the focus.
  def handle_event("add_tag", %{"label" => label}, socket) do
    %{document: document, current_user: user} = socket.assigns

    case Document.add_tag(user, document.id, label) do
      {:ok, _tag} ->
        {:noreply, close_tag_form(socket)}

      {:error, :invalid} ->
        {:noreply, socket}

      {:error, _} ->
        {:noreply,
         put_flash(socket, :error, gettext("You cannot change the tags of this document"))}
    end
  end

  def handle_event("remove_tag", %{"id" => tag_id}, socket) do
    %{document: document, current_user: user} = socket.assigns

    case Document.remove_tag(user, document.id, tag_id) do
      :ok ->
        {:noreply, socket}

      {:error, _} ->
        {:noreply,
         put_flash(socket, :error, gettext("You cannot change the tags of this document"))}
    end
  end

  def handle_event("toggle_share", _params, %{assigns: %{sharing?: true}} = socket),
    do: {:noreply, assign(socket, sharing?: false)}

  def handle_event("close_share", _params, socket),
    do: {:noreply, assign(socket, sharing?: false)}

  # The search modal's index lives while it is open (see SearchModal).
  def handle_event("open_search", _params, socket), do: {:noreply, open_search(socket, nil)}

  # A tag of the document: the search opens on the documents carrying it.
  def handle_event("search_tag", %{"id" => id}, socket) do
    case Enum.find(Document.list_tags(socket.assigns.document.id), &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      tag ->
        Document.record_tag_search(socket.assigns.current_user, tag.id)
        {:noreply, open_search(socket, tag)}
    end
  end

  def handle_event("toggle_document", %{"id" => id}, socket) do
    %{expanded: expanded, documents: documents} = socket.assigns

    if MapSet.member?(expanded, id) do
      {:noreply, assign(socket, expanded: MapSet.delete(expanded, id))}
    else
      {:noreply,
       socket
       |> assign(expanded: MapSet.put(expanded, id))
       |> load_children(List.wrap(documents[id]))}
    end
  end

  # Opened at once, under its parent unfolded.
  def handle_event("new_sub_document", %{"id" => parent_id}, socket) do
    case Document.create_sub_document(socket.assigns.current_user, parent_id) do
      {:ok, document} ->
        {:noreply,
         socket
         |> list_new_document(document)
         |> update(:expanded, &MapSet.put(&1, parent_id))
         |> load_children(List.wrap(socket.assigns.documents[parent_id]))
         |> push_patch(to: ~p"/documents/#{document.id}")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot add a sub-document here"))}
    end
  end

  def handle_event("close_search", _params, socket) do
    # opened by ?search=trash: the address without it
    socket =
      if socket.assigns.search_scope,
        do: push_patch(socket, to: ~p"/documents/#{socket.assigns.document.id}", replace: true),
        else: socket

    # the trash, maybe emptied there
    {:noreply, socket |> close_search() |> reload_trash()}
  end

  def handle_event("pick_sidebar_scope", %{"scope" => "tree"}, socket) do
    {:noreply, assign(socket, sidebar_scope: :tree)}
  end

  def handle_event("pick_sidebar_scope", %{"scope" => scope}, socket) do
    case Enum.find(Keyword.keys(PadocsWeb.SearchModal.scopes()), &(Atom.to_string(&1) == scope)) do
      nil ->
        {:noreply, socket}

      scope ->
        {:noreply,
         socket
         |> assign(sidebar_scope: scope, scope_limit: @scope_page)
         |> load_scope()
         |> reload_trash()}
    end
  end

  def handle_event("more_sidebar_documents", _params, socket) do
    {:noreply, socket |> update(:scope_limit, &(&1 + @scope_page)) |> load_scope()}
  end

  # From the sidebar's trash
  def handle_event("restore_document", %{"id" => id}, socket) do
    case Document.restore_document(socket.assigns.current_user, id) do
      {:ok, document} ->
        message = gettext("“%{title}” restored", title: document.title || gettext("Untitled"))
        {:noreply, apply_document_restored(socket, message)}

      {:error, _} ->
        {:noreply, reload_trash(socket)}
    end
  end

  # A Word or OpenDocument file, made from the editor by the DocumentEditor
  # hook, which answers with export_done or export_failed.
  def handle_event("export", %{"format" => format}, socket) when format in ["docx", "odt"] do
    {:noreply,
     push_event(socket, "export_document", %{
       format: format,
       filename: Document.export_filename(socket.assigns.document)
     })}
  end

  def handle_event("export_done", %{"missing_files" => missing}, socket)
      when is_integer(missing) and missing > 0 do
    message =
      ngettext(
        "An image could not be fetched: the export is without it",
        "%{count} images could not be fetched: the export is without them",
        missing
      )

    {:noreply, put_flash(socket, :error, message)}
  end

  def handle_event("export_done", _params, socket), do: {:noreply, socket}

  def handle_event("export_failed", _params, socket),
    do: {:noreply, put_flash(socket, :error, gettext("The export failed"))}

  # With its sub-documents; the page then opens another document. The other
  # pages showing them leave them too (see the :document_deleted message).
  def handle_event("trash_document", _params, socket) do
    document = socket.assigns.document

    case Document.trash_document(socket.assigns.current_user, document.id) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, %{
           message:
             gettext("“%{title}” put in the trash", title: document.title || gettext("Untitled")),
           link: {gettext("See the trash"), ~p"/documents?search=trash"}
         })
         |> push_navigate(to: ~p"/documents")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot delete this document"))}
    end
  end

  def handle_event("open_history", _params, socket), do: {:noreply, open_history(socket)}

  def handle_event("close_history", _params, socket) do
    {:noreply, socket |> hide_version() |> assign(history_open?: false, versions: %{})}
  end

  # The version's state goes to the DocumentEditor hook, which shows it read
  # only in place of the editor.
  def handle_event("show_version", %{"id" => id}, socket) when is_integer(id) do
    %{document: document, current_user: user, versions: versions} = socket.assigns

    with {:ok, version} <- Map.fetch(versions, id),
         {:ok, state} <- Document.version_state(user, document.id, id) do
      {:noreply,
       socket
       |> assign(viewed_version: version)
       |> push_event("show_version", %{state: Base.encode64(state)})}
    else
      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, gettext("You can no longer read this document"))}

      _ ->
        {:noreply,
         socket
         |> open_history()
         |> put_flash(:info, gettext("This version was merged with a more recent one"))}
    end
  end

  def handle_event("hide_version", _params, socket), do: {:noreply, hide_version(socket)}

  # Done by the editor, as an edit of this user: the content of the version
  # replaces the document's (see the DocumentEditor hook), which tells when it
  # is done.
  def handle_event("restore_version", _params, socket) do
    if socket.assigns.can_edit? and socket.assigns.viewed_version do
      {:noreply, push_event(socket, "restore_version", %{})}
    else
      {:noreply, put_flash(socket, :error, gettext("You cannot edit this document"))}
    end
  end

  def handle_event("version_restored", _params, socket) do
    message =
      case socket.assigns.viewed_version do
        %{ended_at: at} ->
          gettext("Version of %{at} UTC restored",
            at: Calendar.strftime(at, gettext("%m/%d/%Y at %H:%M"))
          )

        nil ->
          gettext("Version restored")
      end

    {:noreply,
     socket
     |> assign(viewed_version: nil, history_open?: false, versions: %{})
     |> put_flash(:info, message)}
  end

  def handle_event("restore_failed", _params, socket),
    do: {:noreply, put_flash(socket, :error, gettext("The version could not be restored"))}

  def handle_event("open_move", _params, %{assigns: %{can_share?: true}} = socket) do
    {:noreply, assign(socket, moving?: true, move_destinations: move_destinations(socket))}
  end

  def handle_event("open_move", _params, socket), do: {:noreply, socket}

  def handle_event("close_move", _params, socket),
    do: {:noreply, assign(socket, moving?: false, move_destinations: [])}

  # Before or after another document, from the sidebar (see the DocumentTree
  # hook): ordered among its siblings, or moved there.
  def handle_event(
        "place_document",
        %{"id" => id, "sibling_id" => sibling_id, "place" => place},
        socket
      )
      when place in ["before", "after"] do
    place = if place == "before", do: :before, else: :after

    case Document.place_document(socket.assigns.current_user, id, sibling_id, place) do
      {:ok, _document} ->
        {:noreply, socket}

      {:error, :cycle} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           gettext("A document cannot go under itself or one of its sub-documents")
         )}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot move this document here"))}
    end
  end

  # From the sidebar (see the DocumentTree hook) or the move panel; an empty
  # or missing parent is the root. The new parent is unfolded.
  def handle_event("move_document", %{"id" => id} = params, socket) do
    parent_id = if params["parent_id"] in [nil, ""], do: nil, else: params["parent_id"]

    case Document.move_document(socket.assigns.current_user, id, parent_id) do
      {:ok, document} ->
        {:noreply,
         socket
         |> assign(moving?: false, move_destinations: [])
         |> put_moved(document.id, document.parent_id)
         |> update(:expanded, &if(parent_id, do: MapSet.put(&1, parent_id), else: &1))
         |> put_flash(
           :info,
           gettext("“%{title}” moved", title: document.title || gettext("Untitled"))
         )}

      {:error, :cycle} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           gettext("A document cannot go under itself or one of its sub-documents")
         )}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot move this document here"))}
    end
  end

  def handle_event("toggle_share", _params, %{assigns: %{can_share?: true}} = socket) do
    %{current_user: user, document: document} = socket.assigns

    {:noreply,
     socket
     |> assign(
       sharing?: true,
       share_form: share_form(),
       public_token:
         case Document.public_link_token(user, document.id) do
           {:ok, token} -> token
           {:error, _} -> nil
         end,
       inherited_accesses:
         Document.list_inherited_accesses(
           socket.assigns.current_user,
           socket.assigns.document.id
         )
     )
     |> stream(:members, members(socket), reset: true)}
  end

  def handle_event("toggle_share", _params, socket), do: {:noreply, socket}

  def handle_event("share", %{"share" => params}, socket) do
    case Document.share_document(socket.assigns.current_user, socket.assigns.document.id, params) do
      {:ok, member} ->
        {:noreply,
         socket
         |> assign(share_form: share_form())
         |> stream_insert(:members, member)
         |> put_flash(:info, gettext("Document shared with %{email}", email: member.email))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, share_form: to_form(changeset, as: "share"))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot share this document"))}
    end
  end

  def handle_event("change_role", %{"member" => %{"membership_id" => id, "role" => role}}, socket) do
    case Document.change_member_role(socket.assigns.current_user, id, role) do
      {:ok, member} ->
        {:noreply,
         socket
         |> stream_insert(:members, member)
         |> put_flash(:info, role_changed_message(member))}

      _ ->
        {:noreply,
         put_flash(socket, :error, gettext("The role of this member could not be changed"))}
    end
  end

  def handle_event("remove_member", %{"id" => id}, socket) do
    case Document.remove_member(socket.assigns.current_user, id) do
      :ok -> {:noreply, stream_delete_by_dom_id(socket, :members, "members-#{id}")}
      _ -> {:noreply, put_flash(socket, :error, gettext("This member could not be removed"))}
    end
  end

  # A new token each time: the previous link, if any, stops working.
  def handle_event("enable_public_link", _params, socket) do
    %{current_user: user, document: document} = socket.assigns

    case Document.enable_public_link(user, document.id) do
      {:ok, token} ->
        {:noreply,
         socket |> assign(public_token: token) |> put_flash(:info, gettext("Public link created"))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot share this document"))}
    end
  end

  def handle_event("disable_public_link", _params, socket) do
    %{current_user: user, document: document} = socket.assigns

    case Document.disable_public_link(user, document.id) do
      :ok ->
        {:noreply,
         socket |> assign(public_token: nil) |> put_flash(:info, gettext("Public link disabled"))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot share this document"))}
    end
  end

  # The title field is a textarea so that long titles wrap: a title is still
  # one line, so the line breaks it may send (without JavaScript) become spaces.
  def handle_event("update_title", %{"title" => title}, socket) when is_binary(title) do
    title = String.replace(title, ~r/[ \t]*[\r\n]+[ \t]*/, " ")

    case Document.rename_document(socket.assigns.current_user, socket.assigns.document, title) do
      {:ok, document} ->
        {:noreply, put_title(socket, document)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You cannot rename this document"))}
    end
  end

  def handle_event("update_title", _params, socket), do: {:noreply, socket}

  defp put_title(socket, document) do
    socket
    |> assign(
      document: document,
      page_title: document.title || gettext("Untitled"),
      title_form: to_form(%{"title" => document.title})
    )
    |> list_document(document)
  end

  # Updates `document` in the sidebar.
  defp list_document(socket, document) do
    update(
      socket,
      :documents,
      &Map.update(
        &1,
        document.id,
        document,
        fn listed -> %{listed | title: document.title, updated_at: document.updated_at} end
      )
    )
  end

  # A new document, shown in the sidebar.
  # The state of a document of an archive, or an empty one for a folder.
  defp archive_state(nil), do: {:ok, Yex.encode_state_as_update!(Yex.Doc.new())}
  defp archive_state(state) when is_binary(state), do: Base.decode64(state)
  defp archive_state(_state), do: :error

  defp integer(value) when is_integer(value) and value >= 0, do: value
  defp integer(_value), do: 0

  defp list_new_document(socket, document),
    do: update(socket, :documents, &Map.put(&1, document.id, document))

  # The document of `id` now under the document of `parent_id`, `nil` for the
  # root, in the sidebar and, if it is the open document or one of its
  # ancestors, in the breadcrumb.
  defp put_moved(socket, id, parent_id) do
    %{documents: documents, document: document, ancestors: ancestors} = socket.assigns

    socket =
      cond do
        Map.has_key?(documents, id) ->
          assign(socket, documents: Map.update!(documents, id, &%{&1 | parent_id: parent_id}))

        # moved under a document whose sub-documents the sidebar lists
        MapSet.member?(socket.assigns.loaded, parent_id) ->
          case Document.get_document(socket.assigns.current_user, id) do
            {:ok, moved} ->
              put_documents(socket, [%{moved | has_children: Document.has_children?(id)}])

            {:error, _} ->
              socket
          end

        true ->
          socket
      end

    cond do
      is_nil(document) ->
        socket

      document.id == id or Enum.any?(ancestors, &(&1.id == id)) ->
        document = if document.id == id, do: %{document | parent_id: parent_id}, else: document
        ancestors = Document.list_ancestors(socket.assigns.current_user, document)

        socket
        |> assign(
          document: document,
          ancestors: ancestors,
          expanded: MapSet.union(socket.assigns.expanded, MapSet.new(ancestors, & &1.id))
        )
        |> put_documents(ancestors)
        |> load_children(ancestors)

      true ->
        socket
    end
  end

  # Where the open document can go: the documents its user can write, but
  # neither it, its descendants nor its parent, each with the titles of its
  # parents (`{document, path}`), by path.
  defp move_destinations(socket) do
    %{document: document, current_user: user} = socket.assigns
    documents = Map.new(Document.list_documents(user), &{&1.id, &1})
    children = Enum.group_by(Map.values(documents), & &1.parent_id, & &1.id)
    excluded = MapSet.new([document.parent_id | subtree(children, document.id)])

    documents
    |> Map.values()
    |> Enum.filter(&(Policy.can?(&1.role, :write) and not MapSet.member?(excluded, &1.id)))
    |> Enum.map(&{&1, title_path(documents, &1)})
    |> Enum.sort_by(fn {document, path} ->
      String.downcase(Enum.join(path ++ [document.title || ""], "/"))
    end)
  end

  # `id` and the ids of its descendants, `children` giving the ids of each
  # document's sub-documents.
  defp subtree(children, id),
    do: [id | Enum.flat_map(Map.get(children, id, []), &subtree(children, &1))]

  # The titles of the parents of `document` among `documents`, from the root.
  defp title_path(documents, document) do
    case Map.get(documents, document.parent_id) do
      nil -> []
      parent -> title_path(documents, parent) ++ [parent.title || gettext("Untitled")]
    end
  end

  defp role_changed_message(%{email: email, role: :editor}),
    do: gettext("%{email} is now an editor", email: email)

  defp role_changed_message(%{email: email}),
    do: gettext("%{email} is now a viewer", email: email)

  # The form inviting an address to the open document.
  defp share_form, do: to_form(Document.change_share(%{role: :viewer}), as: "share")

  # The members of the open document, by email.
  defp members(socket),
    do: Document.list_members(socket.assigns.current_user, socket.assigns.document.id)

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

  defp reload_renamed_document(
         %{assigns: %{document: %{id: document_id} = document}} = socket,
         document_id,
         at,
         retries_left
       ) do
    case Document.get_document(socket.assigns.current_user, document_id) do
      {:ok, fresh} ->
        last_update =
          socket.assigns.last_update
          |> latest_time(fresh.updated_at)
          |> latest_time(at)

        updated_at =
          document.updated_at
          |> latest_time(fresh.updated_at)
          |> latest_time(at)

        if fresh.title == document.title do
          updated = %{document | updated_at: updated_at}

          socket
          |> assign(document: updated, last_update: last_update)
          |> list_document(updated)
        else
          socket
          |> assign(last_update: last_update)
          |> put_title(%{document | title: fresh.title, updated_at: updated_at})
        end

      {:error, _} ->
        socket
    end
  rescue
    DBConnection.ConnectionError ->
      if retries_left > 0 do
        Process.send_after(
          self(),
          {:reload_renamed_document, document_id, at, retries_left - 1},
          @rename_reload_retry_ms
        )
      end

      socket
  end

  defp latest_time(%DateTime{} = current, %DateTime{} = at) do
    if DateTime.compare(at, current) == :lt, do: current, else: at
  end

  defp latest_time(current, nil), do: current
  defp latest_time(_current, at), do: at
end
