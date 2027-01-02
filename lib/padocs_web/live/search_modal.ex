defmodule PadocsWeb.SearchModal do
  @moduledoc """
  A modal searching the documents the user can read, opened from a document's
  menu (see `Padocs.Document.Search`). Each search runs in a task, so that
  the modal stays responsive meanwhile.

  Under the empty field, the user's recent documents, and buttons picking a
  scope: their recent documents, their own, those shared with them, or their
  trash. Picked, it shows in the field like a tag, and lists its documents;
  a query, or a tag, then searches among them. In the trash, a document is
  restored or deleted for good; restoring one sends `{:document_restored,
  message}` to the LiveView, whose tree may show it again, and which shows
  `message`.

  Under the empty field too, the user's 4 most searched tags are offered (see
  `Padocs.Document.top_tags/2`), and "…" lists all of them, by label. Under a
  query, the tags whose label contains it. One picked becomes a filter: the results are then the documents carrying it,
  those matching the query if there is one. The LiveView can open the modal
  filtered by a tag (`initial_tag`), picked on the page.

  Closing (its button, a click outside, Escape) sends `close_search` to the
  LiveView, which stops rendering it.

  It has two layouts, for two jobs:

  - `:modal` (the default), over a document, to switch to another one: the
    field, the documents opened last under it, the results, and a link to
    the list of the documents. No filter, tag or trash: those are the list's.
    Over a document of a tree, `within` its root (the highest the user can
    read), it searches that tree first, listing its documents in its order
    under the empty field; "In “…”", shown in the field, removed (its ✕,
    Backspace in the empty field), searches all the documents.
  - `:page`, the body of the list of the documents (`PadocsWeb.DocumentsLive`),
    to find and sort them out: the filters (scopes), the tags, the trash; its
    results navigate to the document rather than patch it.
  """
  use PadocsWeb, :live_component

  import PadocsWeb.DocumentComponents

  alias Padocs.Document
  alias Padocs.Document.Search

  @scope_names [:recent, :own, :shared, :trash]

  # The documents of "My documents" or "Shared with me" listed at first, and
  # for each "Show more"
  @scope_limit 50

  def mount(socket) do
    {:ok,
     socket
     |> assign(
       form: to_form(%{"query" => ""}, as: "search"),
       loading?: false,
       failed?: false,
       searched?: false,
       # The tags offered: the most searched ones, all of them (all_tags?), or
       # those matching the query (at most 8, see Document.search_tags/2)
       tag_suggestions: [],
       more_tags?: false,
       # How many tags show on small screens
       mobile_tags: 2,
       all_tags?: false,
       tag: nil,
       # The scope picked (see scopes/0), if any, and how many documents the
       # trash has, when it is the scope
       scope: nil,
       trash_count: 0,
       # How many documents of "My documents" or "Shared with me" are listed,
       # and whether there are more ("Show more" lists the next ones)
       scope_limit: @scope_limit,
       more?: false,
       layout: :modal,
       # The root of the tree searched, given by the LiveView; within? false
       # once removed, all the documents searched
       within: nil,
       within?: true,
       # The depth of each document of the tree listed, for its indent
       depths: %{},
       # The ids of the documents of "Shared with me", on the list's page,
       # that the user can take out of it: a link to read saved, a link to
       # write received on them (see Document.leave_link_access/2)
       leavable: MapSet.new(),
       initialized?: false
     )
     |> stream(:results, [])}
  end

  # The first update can bring `initial_tag`, a tag picked on the page, and
  # `initial_scope`, e.g. :trash from a link: the modal opens filtered by them.
  # Later ones bring them again, ignored.
  def update(assigns, socket) do
    {tag, assigns} = Map.pop(assigns, :initial_tag)
    {scope, assigns} = Map.pop(assigns, :initial_scope)
    socket = assign(socket, assigns)

    cond do
      socket.assigns.initialized? ->
        {:ok, socket}

      tag ->
        scope = if scope in @scope_names, do: scope
        {:ok, socket |> assign(initialized?: true, scope: scope) |> put_tag(tag)}

      scope in @scope_names ->
        {:ok, socket |> assign(initialized?: true, scope: scope) |> search("")}

      true ->
        {:ok, socket |> assign(initialized?: true) |> search("")}
    end
  end

  def render(assigns) do
    ~H"""
    <div
      class={@layout == :modal && "modal modal-open"}
      phx-window-keydown={@layout == :modal && "close_search"}
      phx-key={@layout == :modal && "Escape"}
    >
      <section
        id="search-panel"
        role={@layout == :modal && "dialog"}
        aria-modal={@layout == :modal && "true"}
        aria-labelledby="search-title"
        phx-hook={@layout == :modal && "ModalFocus"}
        class={[
          "flex flex-col overflow-hidden rounded-[4px] border border-(--color-border-strong) bg-base-100 p-0",
          if(@layout == :modal,
            do: "modal-box max-h-[85dvh] w-11/12 max-w-3xl shadow-pop sm:max-h-[82dvh]",
            else: "shadow-sheet"
          )
        ]}
      >
        <h2 id="search-title" class="sr-only">{gettext("Search")}</h2>
        <.form
          for={@form}
          id="search-modal-form"
          phx-change="search"
          phx-submit="search"
          phx-target={@myself}
          class="flex items-center gap-2 border-b border-(--color-border) bg-base-100 px-3.5 py-3 sm:px-4"
        >
          <label class="flex min-w-0 flex-1 flex-wrap items-center gap-2">
            <.icon name="hero-magnifying-glass" class="size-4 shrink-0 text-base-content/65" />
            <span
              :if={within(@within, @within?)}
              id="search-within"
              class="flex min-w-0 max-w-[calc(100%-1.5rem)] shrink items-center gap-1 sm:max-w-64 rounded-[2px] border border-(--color-border-strong) bg-base-200 px-1.5 py-0.5 font-mono text-[11px]"
            >
              <.icon name="tree" class="size-3 shrink-0" />
              <span class="truncate">
                {gettext("In “%{title}”", title: @within.title || gettext("Untitled"))}
              </span>
              <button
                id="search-clear-within"
                type="button"
                data-search-remove
                phx-click={
                  JS.push("clear_within", target: @myself) |> JS.focus(to: "#search-modal-query")
                }
                aria-label={gettext("Search all the documents")}
                title={gettext("Search all the documents")}
                class="shrink-0 cursor-pointer opacity-65 transition-opacity hover:opacity-100"
              >
                <.icon name="hero-x-mark-micro" class="size-3" />
              </button>
            </span>
            <span
              :if={@scope}
              id="search-active-scope"
              class="flex shrink-0 items-center gap-1 rounded-[2px] border border-(--color-border-strong) bg-base-200 px-1.5 py-0.5 font-mono text-[11px]"
            >
              <.icon name={scope_icon(@scope)} class="size-3" />
              {scope_label(@scope)}
              <button
                id="search-clear-scope"
                type="button"
                data-search-remove
                phx-click={
                  JS.push("clear_scope", target: @myself) |> JS.focus(to: "#search-modal-query")
                }
                aria-label={gettext("Remove “%{filter}”", filter: scope_label(@scope))}
                class="cursor-pointer opacity-65 transition-opacity hover:opacity-100"
              >
                <.icon name="hero-x-mark-micro" class="size-3" />
              </button>
            </span>
            <.tag_badge :if={@tag} id="search-active-tag" tag={@tag} class="shrink-0">
              <button
                id="search-clear-tag"
                type="button"
                data-search-remove
                phx-click={
                  JS.push("clear_tag", target: @myself) |> JS.focus(to: "#search-modal-query")
                }
                aria-label={gettext("Remove the filter “%{filter}”", filter: @tag.label)}
                class="-mr-1 cursor-pointer opacity-65 transition-opacity hover:opacity-100"
              >
                <.icon name="hero-x-mark-micro" class="size-3" />
              </button>
            </.tag_badge>
            <input
              id="search-modal-query"
              name={@form[:query].name}
              type="search"
              value={@form[:query].value}
              placeholder={
                cond do
                  within(@within, @within?) -> gettext("Search this tree")
                  @tag || @scope -> gettext("Search these documents")
                  true -> gettext("Search the documents")
                end
              }
              autocomplete="off"
              phx-debounce="300"
              phx-mounted={@layout == :modal && JS.focus()}
              phx-hook="SearchNav"
              role="combobox"
              aria-expanded="true"
              aria-autocomplete="list"
              aria-controls="search-results"
              class="min-w-28 grow rounded-[2px] bg-transparent text-[14.5px] placeholder:text-base-content/65"
            />
            <span
              :if={@loading?}
              id="search-modal-loading"
              class="loading loading-spinner loading-xs text-base-content/65"
              aria-label={gettext("Searching")}
            ></span>
          </label>
          <button
            :if={@layout == :modal}
            id="search-close"
            type="button"
            phx-click="close_search"
            aria-label={gettext("Close")}
            class="inline-flex size-6 shrink-0 cursor-pointer items-center justify-center rounded-[3px] text-base-content/65 transition-colors hover:bg-base-200 hover:text-base-content"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </.form>
        <%!-- Filter sub-bar: tags and scopes --%>
        <div
          :if={
            @layout == :page and
              (@tag_suggestions != [] or browsing?(@scope, @tag, @form) or
                 (@scope == :trash and @trash_count > 0))
          }
          class="flex flex-wrap items-center justify-between gap-2 border-b border-(--color-border) bg-(--color-surface-subtle) px-3.5 py-2 sm:px-4"
        >
          <div
            :if={@tag_suggestions != []}
            id="search-tags"
            class="flex max-h-24 flex-wrap items-center gap-1.5 overflow-y-auto"
          >
            <span class="font-mono text-[10.5px] uppercase tracking-wider text-base-content/65">
              {gettext("Tags:")}
            </span>
            <button
              :for={{tag, index} <- Enum.with_index(@tag_suggestions)}
              id={"search-tag-#{tag.id}"}
              type="button"
              phx-click={
                JS.push("pick_tag", value: %{id: tag.id}, target: @myself)
                |> JS.focus(to: "#search-modal-query")
              }
              data-extra-tag={index >= @mobile_tags and !@all_tags?}
              class={[
                "flex cursor-pointer",
                (index >= @mobile_tags and !@all_tags?) && "max-sm:hidden"
              ]}
            >
              <.tag_badge
                tag={tag}
                class="transition-[filter] hover:brightness-95 dark:hover:brightness-125"
              />
            </button>
            <button
              :if={@more_tags?}
              id="search-more-tags"
              type="button"
              phx-click={
                JS.push("show_all_tags", target: @myself) |> JS.focus(to: "#search-modal-query")
              }
              title={gettext("All the tags")}
              aria-label={gettext("Show all the tags")}
              class="cursor-pointer px-1 font-mono text-xs tracking-widest text-base-content/65 transition-colors hover:text-base-content"
            >
              …
            </button>
            <button
              :if={!@more_tags? and !@all_tags? and length(@tag_suggestions) > @mobile_tags}
              id="search-more-tags-mobile"
              type="button"
              phx-click={
                JS.remove_class("max-sm:hidden", to: "#search-tags [data-extra-tag]")
                |> JS.hide()
              }
              title={gettext("All the tags")}
              aria-label={gettext("Show all the tags")}
              class="cursor-pointer px-1 font-mono text-xs tracking-widest text-base-content/65 transition-colors hover:text-base-content sm:hidden"
            >
              …
            </button>
          </div>
          <div
            :if={browsing?(@scope, @tag, @form)}
            id="search-scopes"
            class="flex flex-wrap items-center gap-1.5"
          >
            <button
              :for={{name, {label, icon, _empty}} <- scopes()}
              id={"search-scope-#{name}"}
              type="button"
              phx-click={
                JS.push("pick_scope", value: %{scope: name}, target: @myself)
                |> JS.focus(to: "#search-modal-query")
              }
              class="flex cursor-pointer items-center gap-1 rounded-[2px] border border-(--color-border) bg-base-100 px-2 py-0.5 font-mono text-[11px] text-base-content/75 transition-colors hover:border-(--color-border-strong) hover:text-base-content"
            >
              <.icon name={icon} class="size-3" /> {label}
            </button>
          </div>
          <div :if={@scope == :trash and @trash_count > 0} class="ml-auto">
            <button
              id="search-empty-trash"
              type="button"
              phx-click="empty_trash"
              phx-target={@myself}
              data-confirm={gettext("Delete for good all the documents of the trash?")}
              class="cursor-pointer font-mono text-xs text-error decoration-dotted underline-offset-2 hover:underline"
            >
              {gettext("Empty the trash")}
            </button>
          </div>
        </div>
        <%!-- What the list shows before any query or filter --%>
        <p
          :if={browsing?(@scope, @tag, @form)}
          id="search-listing"
          class="px-4 pt-3 font-mono text-[10.5px] uppercase tracking-wider text-base-content/70"
        >
          {if(within(@within, @within?),
            do: gettext("Documents of the tree"),
            else: gettext("Opened recently")
          )}
        </p>
        <%!-- Best match first. ↑ ↓ and Enter in the field select and open them --%>
        <ul
          id="search-results"
          role="listbox"
          aria-label={gettext("Results")}
          phx-update="stream"
          class={[
            "flex min-h-0 flex-1 flex-col gap-2 px-3 py-2.5 sm:px-4",
            @layout == :modal && "overflow-y-auto"
          ]}
        >
          <li
            id="search-results-empty"
            class="hidden py-8 text-center font-mono text-xs text-base-content/60 only:block"
          >
            <%= cond do %>
              <% @failed? -> %>
                {gettext("The search is not available")}
              <% @searched? -> %>
                {gettext("No result")}
              <% true -> %>
                {scope_empty_text(@scope || :recent)}
            <% end %>
          </li>
          <%= for {id, document} <- @streams.results do %>
            <li :if={document.deleted_at} id={id}>
              <.trashed_card document={document} myself={@myself} />
            </li>
            <li
              :if={!document.deleted_at}
              id={id}
              role="option"
              class={[
                depth_indent(Map.get(@depths, document.id, 0)),
                "[&[aria-selected=true]>div]:border-(--color-border-strong) [&[aria-selected=true]>div]:bg-(--color-surface-subtle) [&[aria-selected=true]>div]:shadow-[inset_3px_0_0_var(--color-primary)]"
              ]}
            >
              <.document_card
                document={document}
                snippet={document.snippet}
                navigate?={@layout == :page}
                leave_target={MapSet.member?(@leavable, document.id) && @myself}
                on_tag={
                  @layout == :page &&
                    (&(JS.push("filter_tag", value: %{id: &1.id}, target: @myself)
                       |> JS.focus(to: "#search-modal-query")))
                }
              />
            </li>
          <% end %>
        </ul>
        <div :if={@more?} class="px-3 pb-3 sm:px-4">
          <button
            id="search-more"
            type="button"
            phx-click="more"
            phx-target={@myself}
            class="btn btn-sm w-full"
          >
            {gettext("Show more")}
          </button>
        </div>
        <div class="flex items-center justify-between gap-3 border-t border-(--color-border) bg-(--color-surface-subtle) px-4 py-2 font-mono text-[11px] text-base-content/70">
          <p class="hidden sm:block">
            {if(@layout == :modal,
              do: gettext("↑ ↓ to choose · Enter to open · Esc to close"),
              else: gettext("↑ ↓ to choose · Enter to open")
            )}
          </p>
          <%!-- The filters, the tags and the trash are the list's --%>
          <.link
            :if={@layout == :modal}
            id="search-all-documents"
            navigate={~p"/documents"}
            class="ml-auto inline-flex items-center gap-1 text-base-content no-underline decoration-dotted underline-offset-2 hover:underline"
          >
            {gettext("All the documents")}
            <.icon name="hero-arrow-right-micro" class="size-3.5" />
          </.link>
        </div>
      </section>
      <button
        :if={@layout == :modal}
        type="button"
        class="modal-backdrop"
        phx-click="close_search"
        aria-label={gettext("Close")}
        tabindex="-1"
      ></button>
    </div>
    """
  end

  attr :document, :map, required: true
  attr :myself, :any, required: true

  defp trashed_card(assigns) do
    ~H"""
    <div class="flex items-center justify-between gap-2 rounded-[3px] border border-dashed border-(--color-border-strong) bg-(--color-surface-subtle) px-3 py-2.5 sm:gap-4 sm:px-4 sm:py-3">
      <div class="min-w-0">
        <h3 class={[
          "line-clamp-2 text-sm font-medium sm:truncate sm:text-[14.5px]",
          if(@document.title, do: "text-base-content/80", else: "text-base-content/65")
        ]}>
          {@document.title || gettext("Untitled")}
        </h3>
        <p class="font-mono text-[11px] text-base-content/60">
          {gettext("Deleted on %{at} UTC",
            at: Calendar.strftime(@document.deleted_at, gettext("%m/%d/%Y %H:%M"))
          )}
        </p>
      </div>
      <div class="flex shrink-0 items-center gap-1">
        <button
          id={"restore-#{@document.id}"}
          type="button"
          phx-click="restore"
          phx-value-id={@document.id}
          phx-target={@myself}
          aria-label={gettext("Restore “%{title}”", title: @document.title || gettext("Untitled"))}
          title={gettext("Restore")}
          class="btn btn-sm px-2 hover:border-primary hover:bg-primary hover:text-primary-content sm:px-3"
        >
          <.icon name="hero-arrow-uturn-left" class="size-4" />
          <span class="hidden sm:inline">{gettext("Restore")}</span>
        </button>
        <button
          id={"purge-#{@document.id}"}
          type="button"
          phx-click="purge"
          phx-value-id={@document.id}
          phx-target={@myself}
          data-confirm={
            gettext("Delete for good “%{title}” and its sub-documents?",
              title: @document.title || gettext("Untitled")
            )
          }
          aria-label={
            gettext("Delete “%{title}” for good", title: @document.title || gettext("Untitled"))
          }
          title={gettext("Delete for good")}
          class="btn btn-ghost btn-sm btn-square text-error"
        >
          <.icon name="hero-x-mark" class="size-5" />
        </button>
      </div>
    </div>
    """
  end

  @doc """
  The scopes: their label, icon, and the text of their empty list, in the
  user's language (see PadocsWeb.Locale).
  """
  def scopes do
    [
      recent: {gettext("Recent"), "hero-clock", gettext("No document opened recently")},
      own: {gettext("My documents"), "hero-user", gettext("You have no document yet")},
      shared: {gettext("Shared with me"), "hero-users", gettext("No document shared with you")},
      trash: {gettext("Trash"), "hero-trash", gettext("The trash is empty")}
    ]
  end

  defp scope_label(scope), do: scopes() |> Keyword.fetch!(scope) |> elem(0)
  defp scope_icon(scope), do: scopes() |> Keyword.fetch!(scope) |> elem(1)
  defp scope_empty_text(scope), do: scopes() |> Keyword.fetch!(scope) |> elem(2)

  # Neither scope, tag nor query: the scopes are offered.
  defp browsing?(scope, tag, form),
    do: is_nil(scope) and is_nil(tag) and String.trim(form[:query].value || "") == ""

  # The field emptied, like for a tag.
  def handle_event("pick_scope", %{"scope" => scope}, socket) do
    case Enum.find(@scope_names, &(Atom.to_string(&1) == scope)) do
      nil ->
        {:noreply, socket}

      scope ->
        {:noreply,
         socket
         |> assign(scope: scope, scope_limit: @scope_limit)
         |> push_event("search:clear", %{})
         |> search("")
         |> filters_changed()}
    end
  end

  # The next documents of "My documents" or "Shared with me".
  def handle_event("more", _params, socket) do
    {:noreply, socket |> update(:scope_limit, &(&1 + @scope_limit)) |> search_again()}
  end

  def handle_event("clear_within", _params, socket) do
    {:noreply, socket |> assign(within?: false) |> search_again()}
  end

  def handle_event("clear_scope", _params, socket) do
    {:noreply,
     socket
     |> assign(scope: nil)
     |> search(socket.assigns.form[:query].value)
     |> filters_changed()}
  end

  def handle_event("restore", %{"id" => id}, socket) do
    case Document.restore_document(socket.assigns.user, id) do
      {:ok, document} ->
        # The LiveView shows it in its tree if it belongs there, and the
        # flash, which a component's would not reach
        send(
          self(),
          {:document_restored,
           gettext("“%{title}” restored", title: document.title || gettext("Untitled"))}
        )

        {:noreply, search_again(socket)}

      {:error, _} ->
        {:noreply, search_again(socket)}
    end
  end

  # Out of "Shared with me": remove only the link represented by the card
  # (either the saved link to read or the direct link to write), never
  # another access gained since the list was rendered.
  def handle_event("leave_link", %{"kind" => "read", "token" => token}, socket)
      when is_binary(token) and token != "" do
    :ok = Document.unsave_read_link(socket.assigns.user, token)
    {:noreply, search_again(socket)}
  end

  def handle_event("leave_link", %{"kind" => "write", "id" => id}, socket) do
    _ = Document.leave_write_link(socket.assigns.user, id)
    {:noreply, search_again(socket)}
  end

  def handle_event("leave_link", _params, socket) do
    {:noreply, search_again(socket)}
  end

  def handle_event("purge", %{"id" => id}, socket) do
    _ = Document.purge_document(socket.assigns.user, id)
    {:noreply, search_again(socket)}
  end

  def handle_event("empty_trash", _params, socket) do
    :ok = Document.empty_trash(socket.assigns.user)
    {:noreply, search_again(socket)}
  end

  def handle_event("search", %{"search" => %{"query" => query}}, socket) do
    {:noreply, search(socket, query)}
  end

  def handle_event("pick_tag", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.tag_suggestions, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      tag ->
        Document.record_tag_search(socket.assigns.user, tag.id)
        {:noreply, socket |> push_event("search:clear", %{}) |> put_tag(tag) |> filters_changed()}
    end
  end

  # A tag of a result: it becomes the filter, in place of the previous one.
  # Looked up among the tags the user can see, the id coming from the browser.
  def handle_event("filter_tag", %{"id" => id}, socket) do
    case Enum.find(Document.visible_tags(socket.assigns.user), &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      tag ->
        Document.record_tag_search(socket.assigns.user, tag.id)
        {:noreply, socket |> push_event("search:clear", %{}) |> put_tag(tag) |> filters_changed()}
    end
  end

  # Kept until the modal closes: an empty field then offers all the tags.
  def handle_event("show_all_tags", _params, socket) do
    {:noreply, socket |> assign(all_tags?: true) |> put_top_tags()}
  end

  def handle_event("clear_tag", _params, socket) do
    {:noreply,
     socket
     |> assign(tag: nil)
     |> search(socket.assigns.form[:query].value)
     |> filters_changed()}
  end

  # Filters by `tag`, the field emptied: every document carrying it. A query
  # then searches among them in the index, which follows the tags put a few
  # seconds later.
  defp put_tag(socket, tag), do: socket |> assign(tag: tag) |> search("")

  # On the list's page, the filters picked go to the LiveView, which keeps
  # them in the address: a reload, "back" or the preferences find them again.
  defp filters_changed(%{assigns: %{layout: :page, scope: scope, tag: tag}} = socket) do
    send(self(), {:search_filters, scope, tag})
    socket
  end

  defp filters_changed(socket), do: socket

  # The tags offered under the empty field: the 4 most searched, "…" showing
  # whether there are others; or all of them, by label.
  # Over a document, no tag is offered: they are the list's.
  defp put_top_tags(%{assigns: %{layout: :modal}} = socket),
    do: assign(socket, tag_suggestions: [], more_tags?: false)

  defp put_top_tags(%{assigns: %{all_tags?: true}} = socket) do
    assign(socket, tag_suggestions: Document.visible_tags(socket.assigns.user), more_tags?: false)
  end

  defp put_top_tags(%{assigns: %{scope: :trash}} = socket),
    do: assign(socket, tag_suggestions: [], more_tags?: false)

  defp put_top_tags(socket) do
    tags = Document.top_tags(socket.assigns.user, 5)
    assign(socket, tag_suggestions: Enum.take(tags, 4), more_tags?: length(tags) > 4)
  end

  defp search_again(socket), do: search(socket, socket.assigns.form[:query].value)

  # A sub-document of the tree listed, under its parent: up to 3 levels
  defp depth_indent(0), do: nil
  defp depth_indent(1), do: "ml-4 sm:ml-6"
  defp depth_indent(2), do: "ml-8 sm:ml-12"
  defp depth_indent(_depth), do: "ml-12 sm:ml-18"

  # The root of the tree searched, if any (see the moduledoc)
  defp within(%{} = root, true), do: root
  defp within(_root, _within?), do: nil

  defp search(socket, query) do
    # "Show more" only for a scope listed, set below
    socket = assign(socket, form: to_form(%{"query" => query}, as: "search"), more?: false)
    %{user: user, tag: tag, scope: scope} = socket.assigns
    root = within(socket.assigns.within, socket.assigns.within?)

    case {String.trim(query), tag, scope} do
      # In the trash, which the index does not hold: by title
      {query, _tag, :trash} ->
        trash = Document.list_trash(user)

        documents =
          trash
          |> Document.with_tags()
          |> Enum.filter(
            &((is_nil(tag) or Enum.any?(&1.tags, fn t -> t.id == tag.id end)) and
                title_matches?(&1, query))
          )

        socket
        |> assign(loading?: false, trash_count: length(trash))
        |> put_top_tags()
        |> show_results({:ok, documents}, query != "" or tag != nil, tagged?: true)

      # The documents of the tree, in its order, `scope_limit` at most
      {"", nil, nil} when root != nil ->
        {listed, more} =
          user
          |> Document.list_subtree_documents(root.id)
          |> Enum.split(socket.assigns.scope_limit)

        socket
        |> assign(loading?: false, more?: more != [])
        |> show_results({:ok, Enum.map(listed, &elem(&1, 0))}, false,
          depths: Map.new(listed, fn {document, depth} -> {document.id, depth} end)
        )

      # The recent documents, or those of the scope, `scope_limit` at most
      {"", nil, scope} ->
        {documents, more} =
          user
          |> scope_documents(scope || :recent, socket.assigns.scope_limit + 1)
          |> Enum.split(socket.assigns.scope_limit)

        socket
        |> assign(loading?: false, more?: more != [])
        |> put_top_tags()
        |> show_results({:ok, documents}, false)

      # Every document carrying the tag, in the scope
      {"", tag, scope} ->
        documents = Document.list_documents_tagged(user, tag.id)

        socket
        |> assign(loading?: false, tag_suggestions: [], more_tags?: false)
        |> show_results({:ok, in_scope(documents, user, scope)})

      {query, tag, scope} ->
        tag_id = tag && tag.id

        socket
        |> assign(
          loading?: true,
          tag_suggestions:
            if(socket.assigns.layout == :page, do: tag_suggestions(user, query, tag), else: []),
          more_tags?: false
        )
        |> start_async(:search, fn ->
          results =
            user
            |> Search.search(query, tag_id, root && root.id)
            |> in_scope(user, scope)
            |> Document.with_tags()

          {query, {:ok, results}}
        end)
    end
  end

  defp scope_documents(user, :recent, _limit), do: Document.list_recent_documents(user)
  defp scope_documents(user, :own, limit), do: Document.list_own_documents(user, limit)
  defp scope_documents(user, :shared, limit), do: Document.list_shared_documents(user, limit)

  # Those of `documents` in `scope`, in their order.
  defp in_scope(documents, _user, nil), do: documents
  defp in_scope(documents, user, :own), do: Enum.filter(documents, &(&1.owner_id == user.id))
  defp in_scope(documents, user, :shared), do: Enum.reject(documents, &(&1.owner_id == user.id))

  defp in_scope(documents, user, :recent) do
    recent = MapSet.new(Document.list_recent_documents(user), & &1.id)
    Enum.filter(documents, &MapSet.member?(recent, &1.id))
  end

  defp title_matches?(_document, ""), do: true

  defp title_matches?(document, query),
    do: String.contains?(String.downcase(document.title || ""), String.downcase(query))

  defp tag_suggestions(user, query, tag) do
    user
    |> Document.search_tags(query)
    |> Enum.reject(&(tag && &1.id == tag.id))
  end

  # A search replaced by another one is dropped by LiveView; one answering a
  # query since cleared, here.
  def handle_async(:search, {:ok, {query, result}}, socket) do
    if query == String.trim(socket.assigns.form[:query].value) do
      {:noreply, show_results(socket, result, true, tagged?: true)}
    else
      {:noreply, socket}
    end
  end

  def handle_async(:search, {:exit, _reason}, socket),
    do: {:noreply, show_results(socket, {:error, :exit})}

  # `searched?`: the results answer a query or a tag, rather than list a scope.
  defp show_results(socket, result, searched? \\ true, opts \\ [])

  defp show_results(socket, {:ok, documents}, searched?, opts) do
    documents =
      if Keyword.get(opts, :tagged?, false), do: documents, else: with_tags(documents)

    socket
    |> assign(
      loading?: false,
      failed?: false,
      searched?: searched?,
      depths: Keyword.get(opts, :depths, %{}),
      leavable: leavable(socket, documents, searched?)
    )
    |> stream(:results, documents, reset: true)
  end

  defp show_results(socket, {:error, _reason}, _searched?, _opts) do
    socket
    |> assign(loading?: false, failed?: true)
    |> stream(:results, [], reset: true)
  end

  # The tags of the documents, but not of those read by a link saved: their
  # tags are for those with a role (see Document.visible_tags/1).
  defp with_tags(documents) do
    tagged =
      documents
      |> Enum.reject(&Map.get(&1, :link_token))
      |> Document.with_tags()
      |> Map.new(&{&1.id, &1})

    for document <- documents,
        do: Map.get(tagged, document.id, %{document | tags: []})
  end

  # On the list's page, in "Shared with me": the links saved, and the
  # documents whose link to write the user received on them.
  defp leavable(%{assigns: %{layout: :page, scope: :shared}} = socket, documents, false) do
    {saved, others} = Enum.split_with(documents, &Map.get(&1, :link_token))

    socket.assigns.user
    |> Document.direct_link_document_ids(Enum.map(others, & &1.id))
    |> MapSet.union(MapSet.new(saved, & &1.id))
  end

  defp leavable(_socket, _documents, _searched?), do: MapSet.new()
end
