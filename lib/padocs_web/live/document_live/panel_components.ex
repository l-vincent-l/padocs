defmodule PadocsWeb.DocumentLive.PanelComponents do
  @moduledoc """
  Conditional panels and modals for `PadocsWeb.DocumentLive`: history drawer
  and version banner, move modal, and share modal (with its `.CopyLink`
  colocated hook).
  """
  use PadocsWeb, :html

  attr :versions, :any, required: true

  def history_panel(assigns) do
    ~H"""
    <aside
      id="history-panel"
      role="dialog"
      aria-labelledby="history-title"
      phx-hook="ModalFocus"
      phx-window-keydown="close_history"
      phx-key="Escape"
      phx-mounted={
        JS.transition(
          {"transition ease-out duration-200", "translate-x-full opacity-0",
           "translate-x-0 opacity-100"},
          time: 200
        )
        |> JS.focus_first(to: "#history-versions")
      }
      class="fixed inset-y-0 right-0 z-40 flex w-80 max-w-[calc(100vw-2rem)] flex-col border-l border-(--color-border-strong) bg-base-100 shadow-pop"
    >
      <div class="flex items-start justify-between gap-4 border-b border-(--color-border) bg-(--color-surface-subtle) px-4 py-3">
        <div class="min-w-0">
          <h2 id="history-title" class="font-mono text-xs font-medium uppercase tracking-wider">
            {gettext("History")}
          </h2>
          <p class="mt-0.5 text-xs text-base-content/65">
            {gettext("The edits, by minute, then by hour, day and week as they age (UTC).")}
          </p>
        </div>
        <button
          id="history-close"
          type="button"
          phx-click="close_history"
          aria-label={gettext("Close the history")}
          class="btn btn-ghost btn-sm btn-square -mt-1 -mr-2"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
      <ul id="history-versions" phx-update="stream" class="flex-1 overflow-y-auto px-2 py-2">
        <li id="history-empty" class="hidden px-2 py-3 text-sm text-base-content/65 only:block">
          {gettext("No edit saved yet.")}
        </li>
        <li :for={{dom_id, version} <- @versions} id={dom_id}>
          <p
            :if={version.first_of_day?}
            class="px-2 pt-3 pb-1 font-mono text-[11px] font-medium uppercase tracking-wider text-base-content/60 first:pt-1"
          >
            {day_label(version.ended_at)}
          </p>
          <button
            id={"show-version-#{version.id}"}
            type="button"
            phx-click={
              JS.push("show_version", value: %{id: version.id})
              |> JS.remove_attribute("aria-current", to: "#history-versions [aria-current]")
              |> JS.set_attribute({"aria-current", "true"})
            }
            class={[
              "group flex w-full cursor-pointer items-center justify-between gap-2 rounded-[3px] border border-transparent px-2.5 py-1.5 text-left font-mono text-xs",
              "transition-colors duration-100 hover:bg-base-200 focus-visible:border-primary focus-visible:outline-none",
              "aria-[current]:border-primary aria-[current]:bg-primary aria-[current]:text-primary-content"
            ]}
          >
            <span class="tabular-nums">{range_label(version)}</span>
            <span
              :if={version.last?}
              class="text-[11px] text-base-content/60 group-aria-[current]:text-primary-content/85"
            >
              {gettext("the latest")}
            </span>
          </button>
        </li>
      </ul>
    </aside>
    """
  end

  attr :version, :map, required: true
  attr :can_edit?, :boolean, required: true

  def version_banner(assigns) do
    ~H"""
    <div
      id="version-banner"
      role="status"
      class="sticky top-12 z-10 mx-4 mb-3 flex flex-wrap items-center gap-x-3 gap-y-2 rounded-[3px] border border-(--color-border-strong) bg-(--color-surface-subtle) px-3.5 py-2 text-sm shadow-pop lg:mx-[54px]"
    >
      <.icon name="hero-clock" class="size-4 shrink-0 text-primary" />
      <span class="min-w-0 flex-1 basis-56 font-mono text-xs">
        {gettext("Version of %{at} UTC",
          at: Calendar.strftime(@version.ended_at, gettext("%m/%d/%Y at %H:%M"))
        )}
        <span class="text-base-content/65">— {gettext("read only")}</span>
      </span>
      <button
        :if={@can_edit?}
        id="restore-version"
        type="button"
        phx-click="restore_version"
        data-confirm={
          gettext(
            "Replace the content of the document with this version? The edits made since stay in the history."
          )
        }
        class="btn btn-sm btn-primary"
      >
        <.icon name="hero-arrow-uturn-left" class="size-4" /> {gettext("Restore this version")}
      </button>
      <button
        id="leave-version"
        type="button"
        phx-click="hide_version"
        class="btn btn-sm btn-ghost"
      >
        {gettext("Back to the document")}
      </button>
    </div>
    """
  end

  attr :document, :any, required: true
  attr :destinations, :list, required: true, doc: "`{document, path}`, see move_destinations/1"
  attr :can_move_to_root?, :boolean, required: true

  def move_panel(assigns) do
    ~H"""
    <div id="move-modal" class="modal modal-open" phx-window-keydown="close_move" phx-key="Escape">
      <section
        id="move-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="move-title"
        phx-hook="ModalFocus"
        phx-mounted={JS.focus_first(to: "#move-destinations")}
        class="modal-box w-11/12 max-w-lg rounded-[4px] border border-(--color-border-strong) bg-base-100 p-5 shadow-pop sm:p-6"
      >
        <div class="flex items-start justify-between gap-4">
          <div class="min-w-0">
            <h2 id="move-title" class="font-mono text-xs font-medium uppercase tracking-wider">
              {gettext("Move to…")}
            </h2>
            <p class="mt-0.5 truncate text-xs text-base-content/65">
              {gettext("“%{title}” will take the accesses of its new parent.",
                title: @document.title || gettext("Untitled")
              )}
            </p>
          </div>
          <button
            id="move-close"
            type="button"
            phx-click="close_move"
            aria-label={gettext("Close")}
            class="btn btn-ghost btn-sm btn-square -mt-1 -mr-2"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </div>
        <ul
          id="move-destinations"
          class="mt-3 max-h-80 divide-y divide-(--color-border) overflow-y-auto"
        >
          <li :if={@can_move_to_root?}>
            <.move_destination id="move-to-root" document_id={@document.id} parent_id="">
              <.icon name="hero-arrow-up-left" class="size-4 shrink-0 text-base-content/70" />
              <span class="font-medium">{gettext("Root")}</span>
            </.move_destination>
          </li>
          <li :for={{destination, path} <- @destinations}>
            <.move_destination
              id={"move-to-#{destination.id}"}
              document_id={@document.id}
              parent_id={destination.id}
            >
              <.icon name="hero-document-text" class="size-4 shrink-0 text-base-content/70" />
              <span class="flex min-w-0 flex-col">
                <span :if={path != []} class="truncate font-mono text-[11px] text-base-content/60">
                  {Enum.join(path, " / ")}
                </span>
                <span class="truncate">{destination.title || gettext("Untitled")}</span>
              </span>
            </.move_destination>
          </li>
          <li
            :if={@destinations == [] and !@can_move_to_root?}
            id="move-empty"
            class="py-3 text-sm text-base-content/65"
          >
            {gettext("No other document to put it in.")}
          </li>
        </ul>
      </section>
      <button
        type="button"
        class="modal-backdrop"
        phx-click="close_move"
        aria-label={gettext("Close")}
        tabindex="-1"
      ></button>
    </div>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :members, :any, required: true
  attr :inherited, :list, required: true, doc: "see Document.list_inherited_accesses/2"
  attr :current_user_id, :string, required: true
  attr :links, :map, required: true, doc: "see Document.share_links/2"
  attr :inherited_write_link, :map, default: nil, doc: "see Document.inherited_write_link/2"
  attr :link_editors, :any, required: true, doc: "the stream of Document.list_link_editors/3"
  attr :link_editors_count, :integer, required: true

  def share_panel(assigns) do
    ~H"""
    <div id="share-modal" class="modal modal-open" phx-window-keydown="close_share" phx-key="Escape">
      <section
        id="share-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="share-title"
        phx-hook="ModalFocus"
        phx-mounted={JS.focus(to: "#share_email")}
        class="modal-box w-11/12 max-w-2xl rounded-[4px] border border-(--color-border-strong) bg-base-100 p-5 shadow-pop sm:p-6"
      >
        <div class="flex items-start justify-between gap-4">
          <div>
            <h2 id="share-title" class="font-mono text-xs font-medium uppercase tracking-wider">
              {gettext("Share this document")}
            </h2>
            <p class="mt-0.5 text-xs text-base-content/65">
              {gettext("The person must already have an account.")}
            </p>
          </div>
          <button
            id="share-close"
            type="button"
            phx-click="close_share"
            aria-label={gettext("Close")}
            class="btn btn-ghost btn-sm btn-square -mt-1 -mr-2"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </div>
        <.form
          for={@form}
          id="share-form"
          phx-submit="share"
          class="mt-3 flex flex-wrap items-start gap-2 [&_.fieldset]:m-0 [&_.fieldset]:p-0"
        >
          <div class="min-w-56 flex-1">
            <.input
              field={@form[:email]}
              type="email"
              placeholder={gettext("address@example.com")}
              autocomplete="off"
              required
            />
          </div>
          <.input
            field={@form[:role]}
            type="select"
            options={role_options()}
            class="select w-32"
          />
          <button
            id="share-submit"
            class="btn btn-primary"
            phx-disable-with={gettext("Inviting…")}
          >
            {gettext("Invite")}
          </button>
        </.form>
        <ul
          id="members"
          phx-update="stream"
          class="mt-2 divide-y divide-(--color-border)"
        >
          <li id="members-empty" class="hidden py-2 text-sm text-base-content/65 only:block">
            {if @inherited == [],
              do: gettext("Not shared yet."),
              else: gettext("No access of its own to this document.")}
          </li>
          <li
            :for={{id, member} <- @members}
            id={id}
            class="group flex items-center justify-between gap-3 py-2 text-sm"
          >
            <span class="flex min-w-0 items-center gap-2.5">
              <span class="flex size-7 shrink-0 items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-base-200 font-mono text-xs font-medium uppercase">
                {String.first(member.email)}
              </span>
              <span class="truncate">{member.email}</span>
            </span>
            <span class="flex shrink-0 items-center gap-1">
              <.form
                :let={f}
                for={role_form(member)}
                id={"role-#{member.id}"}
                phx-change="change_role"
                class="[&_.fieldset]:m-0 [&_.fieldset]:p-0"
              >
                <.input field={f[:membership_id]} type="hidden" />
                <.input
                  field={f[:role]}
                  type="select"
                  options={role_options()}
                  aria-label={gettext("Role of %{email}", email: member.email)}
                  class={[
                    "select select-xs w-28",
                    if(member.role == :editor,
                      do: "border-primary! bg-primary! text-primary-content",
                      else: "border-(--color-border-strong) bg-base-100 text-base-content"
                    )
                  ]}
                />
              </.form>
              <button
                id={"remove-#{member.id}"}
                type="button"
                phx-click="remove_member"
                phx-value-id={member.id}
                data-confirm={gettext("Remove the access of %{email}?", email: member.email)}
                aria-label={gettext("Remove %{email}", email: member.email)}
                class="btn btn-ghost btn-xs btn-square opacity-60 transition-opacity hover:opacity-100"
              >
                <.icon name="hero-x-mark" class="size-4" />
              </button>
            </span>
          </li>
        </ul>
        <div :if={@inherited != []} id="inherited-accesses" class="mt-5">
          <h3 class="font-mono text-xs font-medium uppercase tracking-wider">
            {gettext("Inherited accesses")}
          </h3>
          <p class="mt-0.5 text-xs text-base-content/65">
            {gettext("Given by the parent documents: they are changed from these documents.")}
          </p>
          <ul class="mt-1 divide-y divide-(--color-border)">
            <li
              :for={access <- @inherited}
              id={"inherited-#{access.user_id}"}
              class="flex items-center justify-between gap-3 py-2 text-sm"
            >
              <span class="flex min-w-0 items-center gap-2.5">
                <span class="flex size-7 shrink-0 items-center justify-center rounded-[3px] border border-dashed border-(--color-border-strong) font-mono text-xs font-medium uppercase text-base-content/65">
                  {String.first(access.email)}
                </span>
                <span class="truncate text-base-content/80">
                  {access.email}<span
                    :if={access.user_id == @current_user_id}
                    class="text-base-content/60"
                  >{gettext("(you)")}</span>
                </span>
              </span>
              <span class="flex min-w-0 shrink-0 items-center gap-2 text-xs text-base-content/65">
                <%= if access.from do %>
                  <.link
                    id={"inherited-#{access.user_id}-from"}
                    patch={~p"/documents/#{access.from.id}"}
                    title={
                      gettext("Inherited from “%{title}”",
                        title: access.from.title || gettext("Untitled")
                      )
                    }
                    class="hidden max-w-40 truncate decoration-dotted underline-offset-2 hover:text-base-content hover:underline sm:inline"
                  >
                    {gettext("via %{title}", title: access.from.title || gettext("Untitled"))}
                  </.link>
                <% else %>
                  <span class="hidden sm:inline">{gettext("via a parent document")}</span>
                <% end %>
                <span class="w-28 rounded-[3px] border border-(--color-border) bg-(--color-surface-subtle) px-2 py-0.5 text-center font-mono text-[11px] whitespace-nowrap">
                  {role_label(access.role)}
                </span>
              </span>
            </li>
          </ul>
        </div>
        <.share_links
          links={@links}
          inherited_write_link={@inherited_write_link}
          editors={@link_editors}
          editors_count={@link_editors_count}
        />
      </section>
      <button
        type="button"
        class="modal-backdrop"
        phx-click="close_share"
        aria-label={gettext("Close")}
        tabindex="-1"
      ></button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :document_id, :string, required: true
  attr :parent_id, :string, required: true
  slot :inner_block, required: true

  defp move_destination(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click="move_document"
      phx-value-id={@document_id}
      phx-value-parent_id={@parent_id}
      class="flex w-full cursor-pointer items-center gap-2 rounded-[3px] px-2 py-2 text-left text-sm transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  attr :links, :map, required: true
  attr :inherited_write_link, :map, default: nil
  attr :editors, :any, required: true
  attr :editors_count, :integer, required: true

  # The two links of the document, independent of each other (see ADR
  # 0014): to read, without an account, this document only; to write, with
  # an account, the document and its sub-documents.
  defp share_links(assigns) do
    ~H"""
    <div id="share-links" class="mt-5 border-t border-(--color-border) pt-4">
      <h3 class="font-mono text-xs font-medium uppercase tracking-wider">{gettext("Links")}</h3>
      <div class="mt-2 grid gap-2.5">
        <.link_card
          id="read-link"
          role="viewer"
          icon="hero-globe-alt"
          title={gettext("Read link")}
          url={@links.viewer && url(~p"/p/#{@links.viewer.token}")}
          description={
            if @links.viewer,
              do:
                gettext(
                  "Anyone with this link reads the document, without an account, but not its sub-documents."
                ),
              else: gettext("To let people without an account read this document, read only.")
          }
          regenerate_confirm={gettext("The current link will stop working. Create a new link?")}
          disable_confirm={
            gettext("Disable the read link? The people who have it will no longer read the document.")
          }
        />
        <.link_card
          id="write-link"
          role="editor"
          icon="hero-pencil-square"
          title={gettext("Write link")}
          url={@links.editor && url(~p"/w/#{@links.editor.token}")}
          description={
            gettext(
              "Whoever opens this link, signed in to an account, edits the document and its sub-documents."
            )
          }
          regenerate_confirm={write_regenerate_confirm(@editors_count)}
          disable_confirm={write_disable_confirm(@editors_count)}
        >
          <div id="link-editors" class="mt-3 border-t border-dashed border-(--color-border) pt-2.5">
            <h4 class="font-mono text-[11px] font-medium uppercase tracking-wider text-base-content/75">
              {gettext("Editors through the link (%{count})", count: @editors_count)}
            </h4>
            <ul
              id="link-editors-list"
              phx-update="stream"
              class="mt-1 divide-y divide-(--color-border)"
            >
              <li
                id="link-editors-empty"
                class="hidden py-1.5 text-xs text-base-content/65 only:block"
              >
                {gettext("Nobody has joined through this link yet.")}
              </li>
              <li
                :for={{id, editor} <- @editors}
                id={id}
                class="flex items-center justify-between gap-3 py-1.5 text-sm"
              >
                <span class="flex min-w-0 items-center gap-2.5">
                  <span class="flex size-6 shrink-0 items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-base-200 font-mono text-[11px] font-medium uppercase">
                    {String.first(editor.email)}
                  </span>
                  <span class="truncate">{editor.email}</span>
                  <span
                    :if={!editor.confirmed?}
                    id={"#{id}-unconfirmed"}
                    title={gettext("This account has not confirmed its address yet")}
                    class="shrink-0 rounded-[2px] border border-warning/50 bg-warning/15 px-1.5 font-mono text-[10.5px] text-base-content"
                  >
                    {gettext("unconfirmed")}
                  </span>
                </span>
                <time
                  datetime={DateTime.to_iso8601(editor.inserted_at)}
                  class="shrink-0 font-mono text-[11px] tabular-nums text-base-content/60"
                >
                  {Calendar.strftime(editor.inserted_at, gettext("%m/%d/%Y"))}
                </time>
              </li>
            </ul>
            <p
              :if={@editors_count > 10}
              id="link-editors-more"
              class="py-1 text-xs text-base-content/65"
            >
              {gettext("and %{count} more", count: @editors_count - 10)}
            </p>
            <p class="mt-1.5 flex items-start gap-1.5 text-xs text-base-content/65">
              <.icon name="hero-information-circle-micro" class="mt-px size-4 shrink-0" />
              {gettext("To exclude someone, renew the link and send the new one to the others.")}
            </p>
          </div>
        </.link_card>
      </div>
      <p
        :if={@inherited_write_link}
        id="inherited-write-link"
        class="mt-2.5 flex items-center gap-1.5 text-xs text-base-content/70"
      >
        <.icon name="hero-pencil-square-micro" class="size-4 shrink-0" />
        <%= if @inherited_write_link.from do %>
          <.link
            id="inherited-write-link-from"
            patch={~p"/documents/#{@inherited_write_link.from.id}?share=1"}
            class="truncate decoration-dotted underline-offset-2 hover:text-base-content hover:underline"
          >
            {ngettext(
              "Write link inherited from “%{title}” · %{count} editor",
              "Write link inherited from “%{title}” · %{count} editors",
              @inherited_write_link.editors_count,
              title: @inherited_write_link.from.title || gettext("Untitled")
            )}
          </.link>
        <% else %>
          <span class="truncate">
            {ngettext(
              "Write link inherited via a parent document · %{count} editor",
              "Write link inherited via a parent document · %{count} editors",
              @inherited_write_link.editors_count
            )}
          </span>
        <% end %>
      </p>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyLink">
        export default {
          mounted() {
            this.el.addEventListener("click", async () => {
              const input = document.querySelector(this.el.dataset.target)
              if (!input) return
              try {
                await navigator.clipboard.writeText(input.value)
              } catch {
                // without the clipboard API (e.g. over plain HTTP), selected for a copy by hand
                input.select()
                return
              }
              this.el.dataset.copied = ""
              clearTimeout(this.timer)
              this.timer = setTimeout(() => delete this.el.dataset.copied, 1500)
            })
          },
          destroyed() { clearTimeout(this.timer) }
        }
      </script>
    </div>
    """
  end

  defp write_regenerate_confirm(0),
    do: gettext("The current link will stop working. Create a new link?")

  defp write_regenerate_confirm(count) do
    ngettext(
      "The current link will stop working, and the editor who joined through it will lose access. Create a new link?",
      "The current link will stop working, and the %{count} editors who joined through it will lose access. Create a new link?",
      count
    )
  end

  defp write_disable_confirm(0),
    do: gettext("Disable the write link? Nobody will be able to join through it anymore.")

  defp write_disable_confirm(count) do
    ngettext(
      "Disable the write link? The editor who joined through it will lose access.",
      "Disable the write link? The %{count} editors who joined through it will lose access.",
      count
    )
  end

  attr :id, :string, required: true
  attr :role, :string, required: true, values: ~w(viewer editor)
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :description, :string, required: true
  attr :url, :string, default: nil, doc: "the link's address; `nil` without a link"
  attr :regenerate_confirm, :string, required: true
  attr :disable_confirm, :string, required: true
  slot :inner_block, doc: "shown under the link, when there is one"

  # A link of the document: created, then copied, renewed (its token
  # replaced) or disabled.
  defp link_card(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "rounded-[3px] border px-3 py-2.5 transition-colors duration-150",
        if(@url,
          do: "border-(--color-border-strong) bg-base-100",
          else: "border-(--color-border) bg-(--color-surface-subtle)"
        )
      ]}
    >
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div class="min-w-0 flex-1">
          <h4 class="flex items-center gap-1.5 text-sm font-medium">
            <.icon name={@icon} class="size-4 shrink-0" /> {@title}
          </h4>
          <p class="mt-0.5 text-xs text-base-content/65">{@description}</p>
        </div>
        <button
          :if={!@url}
          id={"#{@id}-enable"}
          type="button"
          phx-click="enable_link"
          phx-value-role={@role}
          phx-disable-with={gettext("Creating…")}
          class="btn btn-sm"
        >
          <.icon name="hero-link" class="size-4" /> {gettext("Create a link")}
        </button>
      </div>
      <div :if={@url} class="mt-2.5 flex flex-wrap items-center gap-2">
        <input
          id={"#{@id}-url"}
          type="text"
          readonly
          value={@url}
          aria-label={@title}
          phx-click={JS.dispatch("select")}
          class="input input-sm min-w-56 flex-1 font-mono text-xs"
        />
        <button
          id={"#{@id}-copy"}
          type="button"
          phx-hook=".CopyLink"
          data-target={"##{@id}-url"}
          class="group btn btn-sm btn-primary min-w-28"
        >
          <span class="inline-flex items-center gap-1 group-data-[copied]:hidden">
            <.icon name="hero-clipboard" class="size-4" /> {gettext("Copy")}
          </span>
          <span class="hidden items-center gap-1 group-data-[copied]:inline-flex">
            <.icon name="hero-check" class="size-4" /> {gettext("Copied")}
          </span>
        </button>
        <button
          id={"#{@id}-regenerate"}
          type="button"
          phx-click="enable_link"
          phx-value-role={@role}
          data-confirm={@regenerate_confirm}
          title={gettext("Replace with a new link: the current one will stop working")}
          class="btn btn-sm btn-ghost"
        >
          <.icon name="hero-arrow-path" class="size-4" /> {gettext("New link")}
        </button>
        <button
          id={"#{@id}-disable"}
          type="button"
          phx-click="disable_link"
          phx-value-role={@role}
          data-confirm={@disable_confirm}
          class="btn btn-sm btn-ghost text-error"
        >
          <.icon name="hero-link-slash" class="size-4" /> {gettext("Disable")}
        </button>
      </div>
      <%= if @url do %>
        {render_slot(@inner_block)}
      <% end %>
    </div>
    """
  end

  defp day_label(at) do
    today = Date.utc_today()

    case Date.diff(today, DateTime.to_date(at)) do
      0 -> gettext("Today")
      1 -> gettext("Yesterday")
      _ -> Calendar.strftime(at, gettext("%m/%d/%Y"))
    end
  end

  defp range_label(%{started_at: started_at, ended_at: ended_at}) do
    cond do
      DateTime.to_date(started_at) != DateTime.to_date(ended_at) ->
        "#{Calendar.strftime(started_at, gettext("%m/%d %H:%M"))} – #{Calendar.strftime(ended_at, gettext("%m/%d %H:%M"))}"

      Calendar.strftime(started_at, "%H:%M") == Calendar.strftime(ended_at, "%H:%M") ->
        Calendar.strftime(ended_at, "%H:%M")

      true ->
        "#{Calendar.strftime(started_at, "%H:%M")} – #{Calendar.strftime(ended_at, "%H:%M")}"
    end
  end

  defp role_form(member) do
    to_form(%{"membership_id" => member.id, "role" => to_string(member.role)},
      as: "member",
      id: "member-#{member.id}"
    )
  end

  defp role_label(:owner), do: gettext("Owner")
  defp role_label(:editor), do: gettext("Editor")
  defp role_label(:viewer), do: gettext("Viewer")

  defp role_options, do: [{role_label(:viewer), "viewer"}, {role_label(:editor), "editor"}]
end
