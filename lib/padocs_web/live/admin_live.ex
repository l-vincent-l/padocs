defmodule PadocsWeb.AdminLive do
  @moduledoc """
  Instance administration page (see ADR 0017), accessible only to signed-in
  administrators (enforced by `PadocsWeb.LiveUserAuth` `:admin_required`).

  Lists the valid addresses configured in `ADMIN_EMAILS` along with their
  account status, and links to the LiveDashboard.
  """
  use PadocsWeb, :live_view

  alias Padocs.Accounts

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user}>
      <div
        id="admin"
        class="space-y-7 rounded-[3px] border border-(--color-border-strong) bg-base-100 p-6 shadow-sheet sm:p-8"
      >
        <div>
          <.link
            id="admin-back"
            navigate={~p"/preferences"}
            class="inline-flex items-center gap-1 font-mono text-xs text-base-content/65 transition-colors hover:text-base-content"
          >
            <.icon name="hero-arrow-left-micro" class="size-4" />
            {gettext("Back to preferences")}
          </.link>
          <h1 class="mt-2 text-2xl font-semibold tracking-tight">{gettext("Administration")}</h1>
        </div>

        <.settings_section id="admin-administrators" title={gettext("Administrators")}>
          <p class="text-xs text-base-content/65">
            {gettext(
              "Accounts whose address is listed in ADMIN_EMAILS and confirmed. Removing an address revokes the role at the next restart."
            )}
          </p>
          <ul
            id="admin-accounts"
            phx-update="stream"
            class="mt-3 divide-y divide-(--color-border) rounded-[3px] border border-(--color-border)"
          >
            <li
              :for={{id, account} <- @streams.admin_accounts}
              id={id}
              class="flex flex-wrap items-center justify-between gap-2 px-3.5 py-2.5 text-sm"
            >
              <span class="flex min-w-0 items-center gap-2">
                <span class="truncate font-mono text-xs sm:text-sm">{account.email}</span>
                <span
                  :if={account.email == @current_user.email}
                  id={"#{id}-you"}
                  data-current-user
                  class="badge badge-neutral badge-xs"
                >
                  {gettext("You")}
                </span>
              </span>
              <.admin_status status={account.status} />
            </li>
          </ul>
        </.settings_section>

        <.settings_section id="admin-tools" title={gettext("Tools")}>
          <div class="flex flex-wrap items-center justify-between gap-3">
            <p class="min-w-0 text-xs text-base-content/65">
              {gettext("LiveDashboard: memory, processes, and metrics of the running application.")}
            </p>
            <%!-- LiveDashboard uses its own live_session: full HTTP load --%>
            <.link
              id="admin-dashboard-link"
              href={~p"/admin/dashboard"}
              class="btn btn-sm group gap-1.5 transition-colors hover:border-primary hover:bg-primary hover:text-primary-content"
            >
              <.icon name="hero-chart-bar" class="size-4" />
              {gettext("Open LiveDashboard")}
              <.icon
                name="hero-arrow-up-right-micro"
                class="size-4 transition-transform group-hover:-translate-y-0.5 group-hover:translate-x-0.5"
              />
            </.link>
          </div>
        </.settings_section>
      </div>
    </Layouts.app>
    """
  end

  attr :status, :atom, required: true

  defp admin_status(assigns) do
    ~H"""
    <%= case @status do %>
      <% :confirmed -> %>
        <span class="badge badge-success badge-sm gap-1" data-status="confirmed">
          <.icon name="hero-check-micro" class="size-3.5" /> {gettext("Confirmed account")}
        </span>
      <% :unconfirmed -> %>
        <span class="badge badge-warning badge-sm gap-1" data-status="unconfirmed">
          <.icon name="hero-clock-micro" class="size-3.5" /> {gettext("Unconfirmed")}
        </span>
      <% :none -> %>
        <span class="badge badge-ghost badge-sm gap-1" data-status="none">
          <.icon name="hero-minus-micro" class="size-3.5" /> {gettext("No account yet")}
        </span>
    <% end %>
    """
  end

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: gettext("Administration"))
     |> stream_configure(:admin_accounts, dom_id: &"admin-account-#{dom_key(&1.email)}")
     |> stream(:admin_accounts, Accounts.list_admin_accounts())}
  end

  # Safe DOM id from an email address (letters, digits, `-`, `_`).
  defp dom_key(email), do: Base.url_encode64(email, padding: false)
end
