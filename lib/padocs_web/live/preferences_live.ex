defmodule PadocsWeb.PreferencesLive do
  @moduledoc """
  The preferences of the signed-in user: the language of the interface
  (posted to `PadocsWeb.LocaleController`, which keeps it on their account
  and comes back here), the theme, palette and document layout (kept in this
  browser, see the root layout), signing out, and sending again the link
  confirming the address when it is not confirmed yet.

  `?return_to=` gives the page it was opened from, which its "Back" link
  leads to: a document, or the list of the documents (with its filter). Only
  those addresses of this site are taken, the list otherwise.
  """
  use PadocsWeb, :live_view

  alias Padocs.Accounts

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} return_to={@return_to}>
      <div
        id="preferences"
        class="space-y-7 rounded-[3px] border border-(--color-border-strong) bg-base-100 p-6 shadow-sheet sm:p-8"
      >
        <div>
          <.link
            id="preferences-back"
            navigate={@return_to}
            class="inline-flex items-center gap-1 font-mono text-xs text-base-content/65 transition-colors hover:text-base-content"
          >
            <.icon name="hero-arrow-left-micro" class="size-4" />
            {if(String.starts_with?(@return_to, "/documents/"),
              do: gettext("Back to the document"),
              else: gettext("Back to the documents")
            )}
          </.link>
          <h1 class="mt-2 text-2xl font-semibold tracking-tight">{gettext("Preferences")}</h1>
        </div>

        <.settings_section id="preferences-language" title={gettext("Language")}>
          <p class="text-xs text-base-content/65">
            {gettext("The language of the interface and of the emails you receive.")}
          </p>
          <.form
            for={%{}}
            id="language-form"
            action={~p"/locale"}
            method="post"
            class="mt-3 grid grid-cols-2 gap-2"
          >
            <.choice
              :for={{locale, name} <- [{"fr", "Français"}, {"en", "English"}]}
              id={"language-#{locale}"}
              type="submit"
              name="locale"
              value={locale}
              lang={locale}
              pressed={locale == @locale}
            >
              {name}
            </.choice>
          </.form>
        </.settings_section>

        <.settings_section id="preferences-theme" title={gettext("Theme")}>
          <p class="text-xs text-base-content/65">
            {gettext("Kept in this browser.")}
          </p>
          <%!-- The theme chosen marks its button through the attributes of
               <html> (see the root layout): no round trip to the server --%>
          <div class="mt-3 grid grid-cols-3 gap-2">
            <.choice
              id="theme-system"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="system"
              class="[[data-theme-source=system]_&]:border-primary [[data-theme-source=system]_&]:bg-accent [[data-theme-source=system]_&]:font-medium"
            >
              <.icon name="hero-computer-desktop" class="size-4" /> {gettext("System")}
            </.choice>
            <.choice
              id="theme-light"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="light"
              class="[[data-theme-source=user][data-theme=light]_&]:border-primary [[data-theme-source=user][data-theme=light]_&]:bg-accent [[data-theme-source=user][data-theme=light]_&]:font-medium"
            >
              <.icon name="hero-sun" class="size-4" /> {gettext("Light")}
            </.choice>
            <.choice
              id="theme-dark"
              phx-click={JS.dispatch("phx:set-theme")}
              data-phx-theme="dark"
              class="[[data-theme-source=user][data-theme=dark]_&]:border-primary [[data-theme-source=user][data-theme=dark]_&]:bg-accent [[data-theme-source=user][data-theme=dark]_&]:font-medium"
            >
              <.icon name="hero-moon" class="size-4" /> {gettext("Dark")}
            </.choice>
          </div>
        </.settings_section>

        <.settings_section id="preferences-palette" title={gettext("Palette")}>
          <p class="text-xs text-base-content/65">
            {gettext("The colors of the interface, kept in this browser.")}
          </p>
          <div class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2">
            <.choice
              id="palette-braun"
              phx-click={JS.dispatch("phx:set-palette")}
              data-phx-palette="braun"
              class="justify-start px-3.5 [[data-palette=braun]_&]:border-primary [[data-palette=braun]_&]:bg-accent [[data-palette=braun]_&]:font-medium"
            >
              <span class="flex items-center gap-1" aria-hidden="true">
                <span class="size-3.5 rounded-[2px] border border-black/15 bg-[#e4e4de]" />
                <span class="size-3.5 rounded-[2px] border border-black/15 bg-[#c24115]" />
              </span>
              <span>{gettext("Atelier Braun")}</span>
            </.choice>
            <.choice
              id="palette-prune"
              phx-click={JS.dispatch("phx:set-palette")}
              data-phx-palette="prune"
              class="justify-start px-3.5 [[data-palette=prune]_&]:border-primary [[data-palette=prune]_&]:bg-accent [[data-palette=prune]_&]:font-medium"
            >
              <span class="flex items-center gap-1" aria-hidden="true">
                <span class="size-3.5 rounded-[2px] border border-black/15 bg-[#e6e4ec]" />
                <span class="size-3.5 rounded-[2px] border border-black/15 bg-[#250e51]" />
                <span class="size-3.5 rounded-[2px] border border-black/15 bg-[#dacff3]" />
              </span>
              <span>{gettext("Atelier Prune")}</span>
            </.choice>
          </div>
        </.settings_section>

        <.settings_section id="preferences-layout" title={gettext("Document layout")}>
          <p class="text-xs text-base-content/65">
            {gettext("How documents are framed on wide screens, kept in this browser.")}
          </p>
          <div class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2">
            <.choice
              id="layout-sheet"
              phx-click={JS.dispatch("phx:set-layout")}
              data-phx-layout="sheet"
              class="justify-start px-3.5 [[data-layout=sheet]_&]:border-primary [[data-layout=sheet]_&]:bg-accent [[data-layout=sheet]_&]:font-medium"
            >
              <.icon name="hero-document" class="size-4" /> {gettext("Framed sheet")}
            </.choice>
            <.choice
              id="layout-full"
              phx-click={JS.dispatch("phx:set-layout")}
              data-phx-layout="full"
              class="justify-start px-3.5 [[data-layout=full]_&]:border-primary [[data-layout=full]_&]:bg-accent [[data-layout=full]_&]:font-medium"
            >
              <.icon name="hero-arrows-pointing-out" class="size-4" /> {gettext("Full width")}
            </.choice>
          </div>
        </.settings_section>

        <.settings_section
          :if={@admin?}
          id="preferences-admin"
          title={gettext("Administration")}
        >
          <div class="flex flex-wrap items-center justify-between gap-3">
            <p class="min-w-0 text-xs text-base-content/65">
              {gettext("Administrators of this instance and monitoring tools.")}
            </p>
            <.link
              id="preferences-admin-link"
              navigate={~p"/admin"}
              class="btn btn-sm group gap-1.5 transition-colors hover:border-primary hover:bg-primary hover:text-primary-content"
            >
              <.icon name="hero-shield-check" class="size-4" />
              {gettext("Open administration")}
              <.icon
                name="hero-arrow-right-micro"
                class="size-4 transition-transform group-hover:translate-x-0.5"
              />
            </.link>
          </div>
        </.settings_section>

        <.settings_section id="preferences-account" title={gettext("Account")}>
          <div class="flex flex-wrap items-center justify-between gap-3">
            <div class="min-w-0">
              <p class="font-mono text-xs text-base-content/65">{gettext("Email address")}</p>
              <p id="account-email" class="truncate text-sm font-medium">{@current_user.email}</p>
            </div>
            <.link
              id="sign-out"
              href={~p"/sign-out"}
              method="delete"
              class="btn btn-sm hover:border-error hover:bg-error hover:text-error-content"
            >
              <.icon name="hero-arrow-right-start-on-rectangle" class="size-4" />
              {gettext("Sign out")}
            </.link>
          </div>
          <div
            :if={is_nil(@current_user.confirmed_at)}
            id="account-unconfirmed"
            class="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-[3px] border border-warning bg-warning/10 px-3.5 py-2.5"
          >
            <p class="flex min-w-0 items-center gap-2 text-xs">
              <.icon name="hero-exclamation-triangle" class="size-4 shrink-0 text-warning" />
              <%= cond do %>
                <% @confirmation_sent -> %>
                  {gettext("A new confirmation link is on its way to your inbox.")}
                <% deadline = Accounts.confirmation_deadline(@current_user) -> %>
                  {gettext(
                    "Your email address is not confirmed yet. Confirm it before %{date}: after that, your password will no longer sign you in.",
                    date: Calendar.strftime(deadline, gettext("%m/%d/%Y"))
                  )}
                <% true -> %>
                  {gettext("Your email address is not confirmed yet.")}
              <% end %>
            </p>
            <button
              id="resend-confirmation"
              type="button"
              phx-click="resend_confirmation"
              phx-disable-with={gettext("Sending…")}
              disabled={@confirmation_sent}
              class="btn btn-sm disabled:opacity-60"
            >
              <.icon
                name={if(@confirmation_sent, do: "hero-check", else: "hero-envelope")}
                class="size-4"
              />
              <%= if @confirmation_sent do %>
                {gettext("Link sent")}
              <% else %>
                {gettext("Resend the confirmation link")}
              <% end %>
            </button>
          </div>
        </.settings_section>
      </div>
    </Layouts.app>
    """
  end

  # A button among several, the one chosen marked: by `pressed`, or by its
  # `class` (the theme, palette, or layout).
  attr :id, :string, required: true
  attr :pressed, :boolean, default: nil
  attr :class, :any, default: nil
  attr :type, :string, default: "button"
  attr :rest, :global, include: ~w(name value lang)
  slot :inner_block, required: true

  defp choice(assigns) do
    ~H"""
    <button
      id={@id}
      type={@type}
      aria-pressed={@pressed != nil && to_string(@pressed)}
      class={[
        "flex cursor-pointer items-center justify-center gap-2 rounded-[3px] border px-3 py-2.5 text-sm transition-colors",
        "hover:border-(--color-border-strong) hover:bg-(--color-surface-subtle) focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary",
        if(@pressed,
          do: "border-primary bg-accent font-medium",
          else: "border-(--color-border) bg-base-100"
        ),
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  def mount(params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: gettext("Preferences"),
       confirmation_sent: false,
       admin?: Accounts.admin?(socket.assigns.current_user),
       return_to: return_to(params)
     )}
  end

  # A document, or the list of the documents and its query: nothing else, so
  # that the link cannot lead off this site.
  defp return_to(%{"return_to" => "/documents" <> rest = path})
       when rest == "" or binary_part(rest, 0, 1) in ["/", "?"] do
    if String.contains?(path, ["//", "\\"]), do: ~p"/documents", else: path
  end

  defp return_to(_params), do: ~p"/documents"

  # One link per visit of the page: the button is then disabled.
  def handle_event(
        "resend_confirmation",
        _params,
        %{assigns: %{confirmation_sent: true}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("resend_confirmation", _params, socket) do
    case Accounts.deliver_confirmation_instructions(
           socket.assigns.current_user,
           &url(~p"/confirm_new_user/#{&1}")
         ) do
      {:ok, _email} ->
        {:noreply, assign(socket, confirmation_sent: true)}

      {:error, :already_confirmed} ->
        {:noreply, put_flash(socket, :info, gettext("Your email address is already confirmed."))}

      {:error, _reason} ->
        {:noreply,
         put_flash(socket, :error, gettext("The email could not be sent. Try again later."))}
    end
  end
end
