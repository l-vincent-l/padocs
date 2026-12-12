defmodule PadocsWeb.DocumentLive.PanelComponents do
  @moduledoc """
  Conditional panels and modals for `PadocsWeb.DocumentLive`: history drawer
  and version banner, move modal, and share modal (with its `.CopyLink`
  colocated hook).
  """
  use PadocsWeb, :html

  attr :versions, :any, required: true

  # The points of the document's history, the last first, by day (see
  # Document.list_versions/2). Choosing one shows it in place of the editor
  # (see version_banner/1). Closed by its button or Escape.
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
      class="fixed inset-y-0 right-0 z-40 flex w-80 max-w-[calc(100vw-2rem)] flex-col border-l-2 border-base-content bg-base-100 shadow-hard"
    >
      <div class="flex items-start justify-between gap-4 border-b-2 border-dotted border-base-content/40 px-4 py-3">
        <div class="min-w-0">
          <h2 id="history-title" class="text-sm uppercase">{gettext("History")}</h2>
          <p class="mt-0.5 text-xs text-base-content/70">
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
          <.icon name="hero-x-mark" class="size-5" />
        </button>
      </div>
      <ul id="history-versions" phx-update="stream" class="flex-1 overflow-y-auto px-2 py-2">
        <li id="history-empty" class="hidden px-2 py-3 text-sm text-base-content/70 only:block">
          {gettext("No edit saved yet.")}
        </li>
        <li :for={{dom_id, version} <- @versions} id={dom_id}>
          <p
            :if={version.first_of_day?}
            class="px-2 pt-3 pb-1 text-xs font-medium uppercase tracking-wide text-base-content/70 first:pt-1"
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
              "group flex w-full cursor-pointer items-center justify-between gap-2 border-2 border-transparent px-2 py-1.5 text-left text-sm",
              "transition-colors duration-100 hover:bg-base-200 focus-visible:border-base-content focus-visible:outline-none",
              "aria-[current]:border-base-content aria-[current]:bg-primary aria-[current]:text-primary-content"
            ]}
          >
            <span class="tabular-nums">{range_label(version)}</span>
            <span
              :if={version.last?}
              class="text-xs text-base-content/70 group-aria-[current]:text-primary-content/80"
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

  # Above the version shown in place of the editor: what it is, restoring it
  # (for those who can write), going back to the document.
  def version_banner(assigns) do
    ~H"""
    <div
      id="version-banner"
      role="status"
      class="sticky top-14 z-20 mx-4 mb-2 flex flex-wrap items-center gap-x-3 gap-y-2 border-2 border-base-content bg-base-200 px-3 py-2 text-sm shadow-hard lg:top-16 lg:mx-[54px]"
    >
      <.icon name="hero-clock" class="size-4 shrink-0" />
      <span class="min-w-0 flex-1 basis-56">
        {gettext("Version of %{at} UTC",
          at: Calendar.strftime(@version.ended_at, gettext("%m/%d/%Y at %H:%M"))
        )}
        <span class="text-base-content/70">— {gettext("read only")}</span>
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
        class="btn btn-sm border-base-content bg-base-100 hover:bg-primary hover:text-primary-content"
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

  # A modal listing where the open document can go: the documents its user
  # can write, each under the titles of its parents, and the root. Closed by
  # its button, a click outside or Escape.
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
        class="modal-box w-11/12 max-w-lg border-2 border-base-content bg-base-100 p-5 shadow-hard sm:p-6"
      >
        <div class="flex items-start justify-between gap-4">
          <div class="min-w-0">
            <h2 id="move-title" class="text-sm uppercase">{gettext("Move to…")}</h2>
            <p class="mt-0.5 truncate text-xs text-base-content/70">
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
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <ul
          id="move-destinations"
          class="mt-3 max-h-80 divide-y-2 divide-dotted divide-base-content/30 overflow-y-auto"
        >
          <li :if={@can_move_to_root?}>
            <.move_destination id="move-to-root" document_id={@document.id} parent_id="">
              <.icon name="hero-arrow-up-left" class="size-4 shrink-0" />
              <span class="font-medium">{gettext("Root")}</span>
            </.move_destination>
          </li>
          <li :for={{destination, path} <- @destinations}>
            <.move_destination
              id={"move-to-#{destination.id}"}
              document_id={@document.id}
              parent_id={destination.id}
            >
              <.icon name="hero-document-text" class="size-4 shrink-0" />
              <span class="flex min-w-0 flex-col">
                <span :if={path != []} class="truncate text-xs text-base-content/70">
                  {Enum.join(path, " / ")}
                </span>
                <span class="truncate">{destination.title || gettext("Untitled")}</span>
              </span>
            </.move_destination>
          </li>
          <li
            :if={@destinations == [] and !@can_move_to_root?}
            id="move-empty"
            class="py-2 text-sm text-base-content/70"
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
  attr :public_token, :string, default: nil

  # A modal that invites an address as viewer or editor, and lists the members,
  # then the accesses inherited from the parents, changed from there, and the
  # public link. Closed by its button, a click outside or Escape.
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
        class="modal-box w-11/12 max-w-2xl border-2 border-base-content bg-base-100 p-5 shadow-hard sm:p-6"
      >
        <div class="flex items-start justify-between gap-4">
          <div>
            <h2 id="share-title" class="text-sm uppercase">{gettext("Share this document")}</h2>
            <p class="mt-0.5 text-xs text-base-content/70">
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
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <.form
          for={@form}
          id="share-form"
          phx-submit="share"
          class="mt-3 flex flex-wrap items-start gap-2"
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
          class="mt-2 divide-y-2 divide-dotted divide-base-content/30"
        >
          <li id="members-empty" class="hidden py-2 text-sm text-base-content/70 only:block">
            {if @inherited == [],
              do: gettext("Not shared yet."),
              else: gettext("No access of its own to this document.")}
          </li>
          <li
            :for={{id, member} <- @members}
            id={id}
            class="group flex items-center justify-between gap-3 py-2 text-sm"
          >
            <span class="flex min-w-0 items-center gap-2">
              <span class="flex size-7 shrink-0 items-center justify-center border-2 border-base-content bg-base-300 text-xs font-medium uppercase">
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
                    "select select-xs w-28 border-base-content",
                    if(member.role == :editor,
                      do: "bg-primary text-primary-content",
                      else: "bg-base-100 text-base-content"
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
          <h3 class="text-xs uppercase">{gettext("Inherited accesses")}</h3>
          <p class="mt-0.5 text-xs text-base-content/70">
            {gettext("Given by the parent documents: they are changed from these documents.")}
          </p>
          <ul class="mt-1 divide-y-2 divide-dotted divide-base-content/30">
            <li
              :for={access <- @inherited}
              id={"inherited-#{access.user_id}"}
              class="flex items-center justify-between gap-3 py-2 text-sm"
            >
              <span class="flex min-w-0 items-center gap-2">
                <span class="flex size-7 shrink-0 items-center justify-center border-2 border-dashed border-base-content/60 text-xs font-medium uppercase text-base-content/70">
                  {String.first(access.email)}
                </span>
                <span class="truncate text-base-content/80">
                  {access.email}<span
                    :if={access.user_id == @current_user_id}
                    class="text-base-content/65"
                  >{gettext("(you)")}</span>
                </span>
              </span>
              <span class="flex min-w-0 shrink-0 items-center gap-2 text-xs text-base-content/70">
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
                <span class="w-28 border-2 border-base-content/40 px-2 py-0.5 text-center whitespace-nowrap">
                  {role_label(access.role)}
                </span>
              </span>
            </li>
          </ul>
        </div>
        <.public_link token={@public_token} />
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
      class="flex w-full cursor-pointer items-center gap-2 px-2 py-2 text-left text-sm transition-colors hover:bg-base-200 focus-visible:bg-base-200 focus-visible:outline-none"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  # The public link of the document (see Document.enable_public_link/2):
  # created, copied, replaced by a new one, or removed.
  attr :token, :string, default: nil

  defp public_link(assigns) do
    ~H"""
    <div id="public-link" class="mt-5 border-t-2 border-dotted border-base-content/30 pt-4">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div class="min-w-0">
          <h3 class="flex items-center gap-1.5 text-xs uppercase">
            <.icon name="hero-globe-alt" class="size-4" /> {gettext("Public link")}
          </h3>
          <p class="mt-0.5 text-xs text-base-content/70">
            <%= if @token do %>
              {gettext(
                "Anyone with this link reads the document, without an account, but not its sub-documents."
              )}
            <% else %>
              {gettext("To let people without an account read this document, read only.")}
            <% end %>
          </p>
        </div>
        <button
          :if={!@token}
          id="public-link-enable"
          type="button"
          phx-click="enable_public_link"
          phx-disable-with={gettext("Creating…")}
          class="btn btn-sm border-base-content bg-base-100"
        >
          <.icon name="hero-link" class="size-4" /> {gettext("Create a link")}
        </button>
      </div>
      <div :if={@token} class="mt-2 flex flex-wrap items-center gap-2">
        <input
          id="public-link-url"
          type="text"
          readonly
          value={url(~p"/p/#{@token}")}
          aria-label={gettext("Public link")}
          phx-click={JS.dispatch("select")}
          class="input input-sm min-w-56 flex-1 border-base-content font-mono text-xs"
        />
        <button
          id="public-link-copy"
          type="button"
          phx-hook=".CopyLink"
          data-target="#public-link-url"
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
          id="public-link-regenerate"
          type="button"
          phx-click="enable_public_link"
          data-confirm={gettext("The current link will stop working. Create a new link?")}
          title={gettext("Replace with a new link: the current one will stop working")}
          class="btn btn-sm btn-ghost"
        >
          <.icon name="hero-arrow-path" class="size-4" /> {gettext("New link")}
        </button>
        <button
          id="public-link-disable"
          type="button"
          phx-click="disable_public_link"
          data-confirm={
            gettext(
              "Disable the public link? The people who have it will no longer read the document."
            )
          }
          class="btn btn-sm btn-ghost text-error"
        >
          <.icon name="hero-link-slash" class="size-4" /> {gettext("Disable")}
        </button>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyLink">
          export default {
            mounted() {
              this.el.addEventListener("click", async () => {
                const input = document.querySelector(this.el.dataset.target)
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

  # The minutes of the range of edits, its day if it spans several.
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

  # The form of a member's role, in their row of the share panel.
  defp role_form(member) do
    to_form(%{"membership_id" => member.id, "role" => to_string(member.role)},
      as: "member",
      id: "member-#{member.id}"
    )
  end

  defp role_label(:owner), do: gettext("Owner")
  defp role_label(:editor), do: gettext("Editor")
  defp role_label(:viewer), do: gettext("Viewer")

  # The roles a member can be given.
  defp role_options, do: [{role_label(:viewer), "viewer"}, {role_label(:editor), "editor"}]
end
