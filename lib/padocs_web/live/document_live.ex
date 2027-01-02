defmodule PadocsWeb.DocumentLive do
  use PadocsWeb, :live_view

  alias Padocs.Accounts
  alias Padocs.Document
  alias Padocs.Document.{Policy, YPersistence}
  alias PadocsWeb.DocumentLive.{HeaderComponents, NavigationComponents, PanelComponents}
  alias PadocsWeb.Presence

  # Bounded retries if reloading a renamed document hits a transient DB pool rejection
  @max_rename_reload_retries 3
  @rename_reload_retry_ms 200

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} full_width own_bar>
      <link phx-track-static rel="stylesheet" href={~p"/assets/js/blocknote.css"} />
      <%!-- The bar, then the sheet, with the panel of the tree beside it when
           opened (see the .TreePanel hook: data-tree-open) --%>
      <div
        id="workspace"
        phx-hook=".TreePanel"
        class="group/workspace flex min-h-dvh flex-col bg-(--color-chrome)"
      >
        <%!-- The padding of the other pages' bar (see Layouts.app) --%>
        <header
          id="document-top-bar"
          phx-hook=".SearchShortcut"
          class="sticky top-0 z-20 flex h-12 shrink-0 items-center justify-between gap-2 border-b border-(--color-border) bg-(--color-chrome) px-2.5 sm:px-3.5"
        >
          <div class="flex min-w-0 flex-1 items-center gap-1.5">
            <%!-- Back to the list of the documents, the root of the breadcrumb --%>
            <Layouts.logo current_user={@current_user} compact?={true} />
            <.icon
              :if={@document}
              name="hero-chevron-right-micro"
              class="hidden size-4 shrink-0 text-base-content/60 sm:block"
            />
            <HeaderComponents.breadcrumb
              :if={@document}
              document={@document}
              ancestors={@ancestors}
              documents={@documents}
              children={NavigationComponents.children(@documents)}
              can_edit?={@can_edit?}
            />
            <%!-- The state of the document, beside its path: not a control --%>
            <HeaderComponents.sync_indicator
              :if={@document}
              last_update={@last_update}
            />
            <%!-- For those who can change it: anyone with its link to read
                 reads it (see the share panel) --%>
            <span
              :if={@document && @can_edit? && @publicly_readable?}
              id="public-badge-doc"
              title={gettext("Anyone with the read link reads this document")}
              class="inline-flex h-5 shrink-0 items-center gap-1 rounded-[2px] border border-(--color-border) bg-(--color-surface-subtle) px-1.5 font-mono text-[11px] text-base-content/70"
            >
              <.icon name="hero-globe-alt" class="size-3.5" />
              <span class="sr-only md:not-sr-only">{gettext("Public")}</span>
            </span>
            <%!-- For viewers: the document can be read, not edited --%>
            <span
              :if={@document && !@can_edit?}
              id="read-only-badge-doc"
              title={gettext("You can read this document, not edit it")}
              class="inline-flex h-5 shrink-0 items-center gap-1 rounded-[2px] border border-(--color-border) bg-(--color-surface-subtle) px-1.5 font-mono text-[11px] text-base-content/70"
            >
              <.icon name="hero-eye" class="size-3.5" />
              <span class="sr-only md:not-sr-only">{gettext("Read only")}</span>
            </span>
          </div>

          <div class="flex shrink-0 items-center gap-2">
            <button
              id="search-button"
              type="button"
              phx-click="open_search"
              aria-label={gettext("Search")}
              aria-keyshortcuts="Control+K Meta+K"
              title={gettext("Search (Ctrl+K)")}
              class="inline-flex size-7 shrink-0 cursor-pointer items-center justify-center rounded-[3px] text-base-content/70 transition-colors hover:bg-base-300 hover:text-base-content"
            >
              <.icon name="hero-magnifying-glass" class="size-4" />
            </button>
            <%!-- Then what is about this document only --%>
            <span
              class="mx-0.5 hidden h-4 w-px shrink-0 bg-(--color-border-strong) sm:block"
              aria-hidden="true"
            ></span>

            <%!-- The other people who have this document open: the user is
                 the account, at the end of the bar --%>
            <ul
              id="viewers"
              class="hidden -space-x-1 sm:flex"
              phx-update="stream"
              title={gettext("Active viewers")}
            >
              <li
                :for={{id, viewer} <- @streams.viewers}
                :if={viewer.id != @current_user.id}
                id={id}
                title={viewer.email}
                class={[
                  "flex size-6 items-center justify-center rounded-[3px] border font-mono text-[10.5px] font-medium uppercase",
                  "transition-transform duration-150 hover:z-10 hover:-translate-y-0.5",
                  "border-(--color-border-strong) bg-base-100 text-base-content"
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
              can_edit?={@can_edit?}
              link_access_source={@link_access_source}
            />

            <%!-- The account: its preferences, which come back here --%>
            <.link
              id="account-link"
              navigate={
                ~p"/preferences?#{[return_to: if(@document, do: ~p"/documents/#{@document.id}", else: ~p"/documents")]}"
              }
              title={gettext("Preferences (%{email})", email: @current_user.email)}
              class="flex size-7 shrink-0 items-center justify-center rounded-full bg-base-content font-mono text-[11px] font-medium uppercase text-base-100 no-underline ring-offset-2 ring-offset-(--color-chrome) transition-shadow hover:ring-2 hover:ring-(--color-border-strong)"
            >
              <span aria-hidden="true">{String.first(to_string(@current_user.email))}</span>
              <span class="sr-only">
                {gettext("Preferences (%{email})", email: @current_user.email)}
              </span>
            </.link>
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

        <div class={[
          "flex min-w-0 flex-1 transition-[padding] duration-200 ease-out",
          @history_open? && "lg:pr-80"
        ]}>
          <NavigationComponents.tree_panel
            current_user={@current_user}
            document={@document}
            ancestors={@ancestors}
            documents={@documents}
            children={NavigationComponents.children(@documents)}
            loaded={@loaded}
            expanded={@expanded}
            active_empty?={@body_empty?}
            deleting={@deleting}
          />
          <div class="doc-stage flex min-w-0 flex-1 flex-col">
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
                    // Enter saves the title and goes on to the text, and line
                    // breaks (pasted text) become spaces. The height is set
                    // again after each LiveView patch, which removes the style
                    // set here, and when the field's width changes. It takes
                    // the focus when an untitled document opens (focus_title).
                    export default {
                      mounted() {
                        this.width = 0
                        this.handleEvent("focus_title", () => {
                          if (this.el.readOnly) return
                          this.el.focus()
                          const end = this.el.value.length
                          this.el.setSelectionRange(end, end)
                        })
                        this.el.addEventListener("keydown", e => {
                          if (e.key !== "Enter" || e.isComposing) return
                          e.preventDefault()
                          // On to the text, at its start (see blocknote.tsx):
                          // leaving the field sends the title at once. Were it
                          // submitted, LiveView would give the focus back to it.
                          document
                            .querySelector("[id^='document-editor-']")
                            ?.dispatchEvent(new CustomEvent("padocs:edit-start"))
                          // the editor not ready yet: the title is saved here
                          if (document.activeElement === this.el) this.el.form.requestSubmit()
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
                  within={@search_within}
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
                  links={@share_links}
                  inherited_write_link={@inherited_write_link}
                  link_editors={@streams.link_editors}
                  link_editors_count={@link_editors_count}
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
        <script :type={Phoenix.LiveView.ColocatedHook} name=".TreePanel">
          // Opens and closes the panel of the tree (the breadcrumb's menus,
          // Ctrl+\\): beside the sheet on a large screen,
          // where the choice is kept in this browser; over it on a small one,
          // closed again by Escape, the backdrop or a document picked there.
          // The attribute goes through this.js(), so that patches keep it.
          const KEY = "padocs:tree"
          const small = () => window.matchMedia("(max-width: 1023px)").matches

          export default {
            mounted() {
              this.open = !small() && this.load()
              this.apply()
              this.handleEvent("close_tree_overlay", () => {
                if (small()) this.set(false)
              })
              this.el.addEventListener("click", e => {
                if (e.target.closest("[data-tree-toggle]")) this.set(!this.open)
                else if (e.target.closest("[data-tree-open]")) {
                  // focus goes back to the breadcrumb's button of the menu
                  const menu = e.target.closest("[popover]")
                  this.opener = menu && document.querySelector(`[popovertarget="${menu.id}"]`)
                  menu?.hidePopover()
                  this.set(true)
                } else if (e.target.closest("[data-tree-close]") && small()) this.set(false)
              })
              this.onKey = e => {
                if ((e.ctrlKey || e.metaKey) && e.key === "\\") {
                  e.preventDefault()
                  if (!this.open) this.opener = document.activeElement
                  this.set(!this.open)
                } else if (e.key === "Escape" && this.open && small()) this.set(false)
              }
              window.addEventListener("keydown", this.onKey)
            },
            destroyed() {
              window.removeEventListener("keydown", this.onKey)
            },
            set(open) {
              const panel = document.getElementById("tree-panel")
              const inside = panel?.contains(document.activeElement)
              this.open = open
              this.apply()
              if (!small()) this.save()
              if (open && small()) document.getElementById("tree-panel-close")?.focus()
              else if (!open && inside) {
                // back to what opened it, else the start of the bar
                const opener = this.opener?.isConnected && this.opener.checkVisibility?.() && this.opener
                ;(opener || document.getElementById("documents-link"))?.focus()
              }
            },
            apply() {
              const js = this.js()
              if (this.open) js.setAttribute(this.el, "data-tree-open", "")
              else js.removeAttribute(this.el, "data-tree-open")
            },
            load() {
              try {
                return JSON.parse(localStorage.getItem(KEY))?.open === true
              } catch {
                return false
              }
            },
            save() {
              try {
                localStorage.setItem(KEY, JSON.stringify({open: this.open}))
              } catch {}
            }
          }
        </script>
      </div>
    </Layouts.app>
    """
  end

  # Keeps `documents` for the breadcrumb and the tree, in place of the same
  # ones kept, which keep whether they have sub-documents if those do not tell.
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

  # Reads the sub-documents of `parents`, of those not read yet: the
  # breadcrumb and the tree show those of the open document, of its
  # ancestors, and of those unfolded.
  defp load_children(socket, parents) do
    %{loaded: loaded, current_user: user} = socket.assigns
    parents = Enum.reject(parents, &MapSet.member?(loaded, &1.id))

    socket
    |> put_documents(Document.list_children(user, parents))
    |> assign(loaded: MapSet.union(loaded, MapSet.new(parents, & &1.id)))
  end

  # Reads again all that the breadcrumb and the tree show, e.g. after a
  # document restored, which may be one of their sub-documents.
  defp reload_tree(socket) do
    %{documents: documents, loaded: loaded} = socket.assigns
    path = if doc = socket.assigns.document, do: [doc | socket.assigns.ancestors], else: []
    parents = for id <- loaded, parent = documents[id], do: parent

    socket
    |> assign(documents: %{}, loaded: MapSet.new())
    |> put_documents(path)
    |> load_children(parents)
  end

  # Revalidates the breadcrumb and every previously loaded tree branch after a
  # link revocation or departure while the open document keeps its role: drops
  # unreadable ancestors/siblings and refreshes surviving parents' roles so a
  # subsequent expand can never read children using a stale role.
  defp refresh_tree_access(socket, document) do
    %{current_user: user, loaded: loaded, expanded: expanded} = socket.assigns
    ancestors = Document.list_ancestors(user, document)
    path = [document | ancestors]
    path_ids = MapSet.new(path, & &1.id)

    kept_parents =
      Enum.reduce(loaded, path, fn id, acc ->
        if MapSet.member?(path_ids, id) do
          acc
        else
          case Document.get_document(user, id) do
            {:ok, fresh_parent} -> [fresh_parent | acc]
            {:error, _} -> acc
          end
        end
      end)

    socket =
      socket
      |> assign(
        document: document,
        ancestors: ancestors,
        documents: %{},
        loaded: MapSet.new()
      )
      |> put_documents(kept_parents)
      |> load_children(kept_parents)

    valid_ids = MapSet.new(Map.keys(socket.assigns.documents))
    assign(socket, expanded: MapSet.intersection(expanded, valid_ids))
  end

  def mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Padocs.PubSub, Document.user_topic(socket.assigns.current_user.id))
    end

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
       # the links of the open document, shown in the share panel (see
       # put_share_links/1), and whether it has a link to read, for its bar
       share_links: %{viewer: nil, editor: nil},
       inherited_write_link: nil,
       share_ancestor_ids: MapSet.new(),
       link_editors_count: 0,
       publicly_readable?: false,
       # the document a link to write gives the user access through, which
       # they may leave (see Document.link_access_source/2)
       link_access_source: nil,
       # left on this page, which then goes back to the list
       left_link?: false,
       # opened via `?share=1`, cleared from the URL when the panel closes
       share_param?: false,
       search_open?: false,
       search_within: nil,
       share_form: nil,
       history_open?: false,
       # the versions listed, by id, and the one shown in place of the editor
       versions: %{},
       viewed_version: nil,
       # The documents of the breadcrumb and the tree, by id: a map rather
       # than a stream, to show them as a tree (see document_items/1). Only
       # those they show, not all those the user can read (thousands, maybe):
       # the open document, its ancestors and the sub-documents of those
       # unfolded (see load_children/2), whose ids are in `loaded`. And the
       # documents unfolded.
       documents: %{},
       loaded: MapSet.new(),
       expanded: MapSet.new(),
       ancestors: [],
       # whether the open document's body is empty (told by its editor), and
       # the empty documents left, deleted a few seconds later (see YPersistence)
       body_empty?: false,
       deleting: MapSet.new(),
       deleting_tokens: %{}
     )
     |> stream(:viewers, [])
     |> stream(:members, [])
     |> stream(:link_editors, [])
     |> stream(:versions, [])}
  end

  # The trash is on the list of the documents: the addresses that opened it
  # over a document go there.
  def handle_params(%{"search" => "trash"}, _uri, socket) do
    {:noreply, push_navigate(socket, to: ~p"/documents?search=trash", replace: true)}
  end

  # Going from one document to another is a live patch: the same process
  # leaves the previous document and opens the next one. Patching to the
  # document already open still closes the search modal (e.g. clicking the
  # current document in the search results).
  # `?share=1` opens the share panel, for those who may share the document
  # (e.g. the link to write an ancestor gives, from the panel of a
  # sub-document).
  def handle_params(%{"id" => id} = params, _uri, socket) do
    socket = apply_document_param(socket, id)

    if params["share"] == "1" and match?(%{id: ^id}, socket.assigns.document) and
         socket.assigns.can_share? and not socket.assigns.sharing?,
       do: {:noreply, socket |> assign(share_param?: true) |> open_share()},
       else: {:noreply, assign(socket, share_param?: params["share"] == "1")}
  end

  defp apply_document_param(%{assigns: %{document: %{id: id}}} = socket, id) do
    if socket.assigns.search_open?, do: close_search(socket), else: socket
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

    # its parents, of the breadcrumb, unfolded in the tree
    ancestors = Document.list_ancestors(socket.assigns.current_user, document)

    socket =
      if socket.assigns.document != nil,
        do: push_event(socket, "close_tree_overlay", %{}),
        else: socket

    # an untitled document, a new one above all, is named first
    socket =
      if connected?(socket) and Policy.can?(document.role, :write) and
           (document.title || "") == "",
         do: push_event(socket, "focus_title", %{}),
         else: socket

    socket
    |> close_search()
    |> update(:deleting, &MapSet.delete(&1, document.id))
    |> update(:deleting_tokens, &Map.delete(&1, document.id))
    |> assign(
      ancestors: ancestors,
      expanded:
        socket.assigns.expanded
        |> MapSet.union(MapSet.new(ancestors, & &1.id))
        |> MapSet.put(document.id),
      document: document,
      can_edit?: Policy.can?(document.role, :write),
      can_share?: Policy.can?(document.role, :share),
      publicly_readable?:
        Policy.can?(document.role, :write) and Document.read_link_token(document.id) != nil,
      link_access_source: Document.link_access_source(socket.assigns.current_user, document.id),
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

  defp close_search(socket), do: assign(socket, search_open?: false)

  # The tree the search looks in first (see SearchModal): from the root of
  # the tree panel, when the document has a parent or sub-documents read.
  defp search_within(%{assigns: %{document: nil}}), do: nil

  defp search_within(%{
         assigns: %{document: document, ancestors: ancestors, documents: documents}
       }) do
    if ancestors != [] or Map.has_key?(NavigationComponents.children(documents), document.id),
      do: List.first(ancestors) || document
  end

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

    socket =
      socket |> unsubscribe_share_ancestors() |> mark_deleting() |> assign(body_empty?: false)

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
  # tree shows it going until :document_deleted, or for 15 s at most.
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

  # A document restored from the trash (see SearchModal): the tree may show
  # it again.
  def handle_info({:document_restored, message}, socket) do
    {:noreply, apply_document_restored(socket, message)}
  end

  # Sub-documents ordered or moved, on this page or another: the tree shows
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

  # Moved on this page or another: the tree shows it under its new parent,
  # and the breadcrumb follows if the open document is among those moved.
  def handle_info({:document_moved, document_id, parent_id}, socket),
    do: {:noreply, put_moved(socket, document_id, parent_id)}

  # The roles of the open document read again (its DocServer does so too): it
  # was put in the trash (the page leaves it on :document_deleted) or
  # restored, or a link to write changed, was accepted or left, on it or an
  # ancestor. The user's role is read again: without access, back to the
  # list; with another role, the page is opened again with it.
  def handle_info(
        {:access_reloaded, document_id},
        %{assigns: %{document: %{id: document_id} = document}} = socket
      ) do
    # Navigation and flash were already initiated on this page by
    # `leave_link_access`; avoid a duplicate redirect or overwritten flash.
    if socket.assigns.left_link? do
      {:noreply, socket}
    else
      case Document.get_document(socket.assigns.current_user, document_id) do
        {:error, _} ->
          # in the trash: :document_deleted follows, which says so
          if trashed?(document_id) do
            {:noreply, socket}
          else
            {:noreply,
             socket
             |> put_flash(:error, gettext("Your access to this document was removed"))
             |> push_navigate(to: ~p"/documents")}
          end

        {:ok, %{role: role}} when role != document.role ->
          {:noreply,
           socket
           |> put_flash(:info, gettext("Your rights on this document changed"))
           |> push_navigate(to: ~p"/documents/#{document.id}")}

        {:ok, fresh_document} ->
          socket =
            socket
            |> assign(
              link_access_source:
                Document.link_access_source(socket.assigns.current_user, document_id)
            )
            |> refresh_tree_access(fresh_document)

          socket =
            if socket.assigns.sharing?, do: put_share_links(socket), else: socket

          {:noreply, socket}
      end
    end
  end

  def handle_info({:access_reloaded, _document_id}, socket), do: {:noreply, socket}

  # A link of the open document changed, or who joined through it, on this
  # page or another.
  def handle_info(
        {:share_links_changed, document_id},
        %{assigns: %{document: %{id: document_id}}} = socket
      ) do
    socket =
      if socket.assigns.sharing? do
        put_share_links(socket)
      else
        if socket.assigns.can_edit?,
          do: assign(socket, publicly_readable?: Document.read_link_token(document_id) != nil),
          else: socket
      end

    {:noreply, socket}
  end

  # A link of an ancestor changed while the share panel is open: refresh the
  # inherited write link notice and its editors count.
  def handle_info({:share_links_changed, ancestor_id}, %{assigns: %{sharing?: true}} = socket) do
    if MapSet.member?(socket.assigns.share_ancestor_ids, ancestor_id) do
      {:noreply, put_share_links(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:share_links_changed, _document_id}, socket), do: {:noreply, socket}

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
    |> reload_tree()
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
    do: {:noreply, close_share_panel(socket)}

  def handle_event("close_share", _params, socket),
    do: {:noreply, close_share_panel(socket)}

  # The quick search, to switch to another document (see SearchModal).
  def handle_event("open_search", _params, socket),
    do: {:noreply, assign(socket, search_open?: true, search_within: search_within(socket))}

  # A tag of the document: the list of the documents, on those carrying it.
  def handle_event("search_tag", %{"id" => id}, socket) do
    case Enum.find(Document.list_tags(socket.assigns.document.id), &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      tag ->
        Document.record_tag_search(socket.assigns.current_user, tag.id)
        {:noreply, push_navigate(socket, to: ~p"/documents?#{[tag: tag.id]}")}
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

  def handle_event("close_search", _params, socket), do: {:noreply, close_search(socket)}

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

  # Before or after another document, from the tree (see the DocumentTree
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

  # From the tree (see the DocumentTree hook) or the move panel; an empty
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

  def handle_event("toggle_share", _params, %{assigns: %{can_share?: true}} = socket),
    do: {:noreply, open_share(socket)}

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

  # A new token each time: the previous link, if any, stops working, and
  # those who joined through a link to write leave.
  def handle_event("enable_link", %{"role" => role}, socket) do
    %{current_user: user, document: document} = socket.assigns

    with {:ok, role} <- link_role(role),
         {:ok, _link} <- Document.enable_link(user, document.id, role) do
      {:noreply,
       socket
       |> put_share_links()
       |> put_flash(:info, link_message(role, :created))}
    else
      _ -> {:noreply, put_flash(socket, :error, gettext("You cannot share this document"))}
    end
  end

  def handle_event("disable_link", %{"role" => role}, socket) do
    %{current_user: user, document: document} = socket.assigns

    with {:ok, role} <- link_role(role),
         :ok <- Document.disable_link(user, document.id, role) do
      {:noreply,
       socket
       |> put_share_links()
       |> put_flash(:info, link_message(role, :disabled))}
    else
      _ -> {:noreply, put_flash(socket, :error, gettext("You cannot share this document"))}
    end
  end

  # The access a link to write gives, on this document or the ancestor it
  # was given on (see Document.link_access_source/2). A role given otherwise
  # stays: the page is opened again with it.
  def handle_event("leave_link_access", _params, socket) do
    %{current_user: user, document: document} = socket.assigns

    with %{document_id: source_id, title: title} <- socket.assigns.link_access_source,
         :ok <- Document.leave_write_link(user, source_id) do
      title = title || gettext("Untitled")

      case Document.get_document(user, document.id) do
        {:error, _} ->
          {:noreply,
           socket
           |> assign(left_link?: true)
           |> put_flash(:info, gettext("You left “%{title}”", title: title))
           |> push_navigate(to: ~p"/documents")}

        {:ok, %{role: role}} when role != document.role ->
          {:noreply,
           socket
           |> assign(left_link?: true)
           |> put_flash(:info, gettext("Your rights on this document changed"))
           |> push_navigate(to: ~p"/documents/#{document.id}")}

        {:ok, fresh_document} ->
          socket =
            socket
            |> assign(link_access_source: Document.link_access_source(user, document.id))
            |> refresh_tree_access(fresh_document)
            |> put_flash(:info, gettext("You left “%{title}”", title: title))

          socket =
            if socket.assigns.sharing?, do: put_share_links(socket), else: socket

          {:noreply, socket}
      end
    else
      _ -> {:noreply, put_flash(socket, :error, gettext("There is no access by link to leave"))}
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

  # Updates `document` in the breadcrumb and the tree.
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

  defp list_new_document(socket, document),
    do: update(socket, :documents, &Map.put(&1, document.id, document))

  # The document of `id` now under the document of `parent_id`, `nil` for the
  # root, in the tree and, if it is the open document or one of its
  # ancestors, in the breadcrumb.
  defp put_moved(socket, id, parent_id) do
    %{documents: documents, document: document, ancestors: ancestors} = socket.assigns

    socket =
      cond do
        Map.has_key?(documents, id) ->
          assign(socket, documents: Map.update!(documents, id, &%{&1 | parent_id: parent_id}))

        # moved under a document whose sub-documents the tree shows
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

        socket =
          socket
          |> assign(
            document: document,
            ancestors: ancestors,
            expanded: MapSet.union(socket.assigns.expanded, MapSet.new(ancestors, & &1.id))
          )
          |> put_documents(ancestors)
          |> load_children(ancestors)

        if socket.assigns.sharing? do
          socket
          |> sync_share_ancestors()
          |> assign(
            inherited_accesses:
              Document.list_inherited_accesses(socket.assigns.current_user, document.id)
          )
          |> put_share_links()
        else
          socket
        end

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

  # The share panel opened: the members, the accesses inherited, the links.
  defp open_share(socket) do
    %{current_user: user, document: document} = socket.assigns

    socket
    |> assign(
      sharing?: true,
      share_form: share_form(),
      inherited_accesses: Document.list_inherited_accesses(user, document.id)
    )
    |> sync_share_ancestors()
    |> stream(:members, members(socket), reset: true)
    |> put_share_links()
  end

  defp close_share_panel(socket) do
    socket = socket |> unsubscribe_share_ancestors() |> assign(sharing?: false)

    if socket.assigns.share_param? and socket.assigns.document do
      socket
      |> assign(share_param?: false)
      |> push_patch(to: ~p"/documents/#{socket.assigns.document.id}", replace: true)
    else
      socket
    end
  end

  # Keeps subscriptions to strict ancestors' `members_topic` while the share
  # panel is open so inherited write-link changes update live.
  defp sync_share_ancestors(socket) do
    next =
      if connected?(socket) and socket.assigns.document do
        MapSet.new(Document.ancestor_ids(socket.assigns.document.id))
      else
        MapSet.new()
      end

    current = socket.assigns.share_ancestor_ids

    if connected?(socket) do
      for id <- MapSet.difference(current, next) do
        Phoenix.PubSub.unsubscribe(Padocs.PubSub, Document.members_topic(id))
      end

      for id <- MapSet.difference(next, current) do
        Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(id))
      end
    end

    assign(socket, share_ancestor_ids: next)
  end

  defp unsubscribe_share_ancestors(socket) do
    if connected?(socket) do
      for id <- socket.assigns.share_ancestor_ids do
        Phoenix.PubSub.unsubscribe(Padocs.PubSub, Document.members_topic(id))
      end
    end

    assign(socket, share_ancestor_ids: MapSet.new())
  end

  # The links of the open document, the link to write it inherits, and the
  # last editors through its own (see PanelComponents.share_panel/1).
  defp put_share_links(socket) do
    %{current_user: user, document: document} = socket.assigns

    links =
      case Document.share_links(user, document.id) do
        {:ok, links} -> links
        {:error, _} -> %{viewer: nil, editor: nil}
      end

    {editors, count} =
      if links.editor, do: Document.list_link_editors(user, document.id), else: {[], 0}

    socket
    |> assign(
      share_links: links,
      inherited_write_link: Document.inherited_write_link(user, document.id),
      link_editors_count: count,
      publicly_readable?: socket.assigns.can_edit? and links.viewer != nil
    )
    |> stream(:link_editors, editors, reset: true)
  end

  defp link_role("viewer"), do: {:ok, :viewer}
  defp link_role("editor"), do: {:ok, :editor}
  defp link_role(_role), do: :error

  defp link_message(:viewer, :created), do: gettext("Read link created")
  defp link_message(:editor, :created), do: gettext("Write link created")
  defp link_message(:viewer, :disabled), do: gettext("Read link disabled")
  defp link_message(:editor, :disabled), do: gettext("Write link disabled")

  # In the trash, or deleted for good.
  defp trashed?(document_id) do
    case Document.get_metadata(document_id) do
      %{deleted_at: nil} -> false
      _ -> true
    end
  end

  # The members of the open document, by email.
  defp members(socket),
    do: Document.list_members(socket.assigns.current_user, socket.assigns.document.id)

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
