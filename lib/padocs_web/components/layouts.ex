defmodule PadocsWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use PadocsWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :current_user, :map, default: nil, doc: "the signed-in user, if any"

  attr :full_width, :boolean,
    default: false,
    doc: "when true, the content spans the whole page instead of a centered column"

  attr :own_bar, :boolean,
    default: false,
    doc:
      "when true, the page has no header: it has its own bar, with the way back to the documents and to the preferences (the document's page)"

  attr :return_to, :string,
    default: nil,
    doc: "the address the preferences come back to, from the header's link (the page itself)"

  attr :documents_page, :boolean,
    default: false,
    doc: "whether the page is the list of the documents, where the logo leads"

  attr :wide, :boolean,
    default: false,
    doc: "when true, the centered column is wider (the list of the documents)"

  attr :sign_in_link, :boolean,
    default: true,
    doc: "when false, the header has no \"Sign in\" link (on the sign-in page itself)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <%!-- The padding of the document's bar (see DocumentLive): the mark stays
         in place from one page to another --%>
    <header
      :if={!@own_bar}
      class="navbar h-12 min-h-12 border-b border-(--color-border) bg-(--color-chrome) px-2.5 sm:px-3.5"
    >
      <div class="flex-1">
        <.logo current_user={@current_user} current?={@documents_page} />
      </div>
      <div class="flex-none">
        <ul class="flex items-center gap-3 text-sm sm:gap-4">
          <%!-- Signed in, the rest is in the preferences --%>
          <li :if={@current_user}>
            <.link
              id="header-preferences-link"
              navigate={
                if(@return_to,
                  do: ~p"/preferences?#{[return_to: @return_to]}",
                  else: ~p"/preferences"
                )
              }
              title={gettext("Preferences")}
              class="flex items-center gap-1.5 hover:underline"
            >
              <span class="hidden sm:inline">{@current_user.email}</span>
              <.icon name="hero-cog-6-tooth" class="size-4" />
              <span class="sr-only">{gettext("Preferences")}</span>
            </.link>
          </li>
          <li :if={!@current_user and @sign_in_link}>
            <.link href={~p"/sign-in"} class="link">{gettext("Sign in")}</.link>
          </li>
          <li :if={!@current_user}>
            <.locale_switch />
          </li>
          <li :if={!@current_user}>
            <.theme_toggle />
          </li>
        </ul>
      </div>
    </header>

    <main :if={@full_width} class="flex-1">
      {render_slot(@inner_block)}
    </main>

    <main
      :if={!@full_width}
      class={["px-4 sm:px-6 lg:px-8", if(@wide, do: "py-8 sm:py-10", else: "py-12 sm:py-16")]}
    >
      <div class={["mx-auto space-y-4", if(@wide, do: "max-w-3xl", else: "max-w-2xl")]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  The way back to the documents, at the start of every bar: the "P" mark,
  then where it leads. Signed in, "Documents" (the label left out on the list
  itself, where the mark is all there is to show); signed out, the name of
  the product, which has nothing else to show then.
  """
  attr :current_user, :map, default: nil
  attr :current?, :boolean, default: false, doc: "whether the page is the list of the documents"
  attr :compact?, :boolean, default: false, doc: "whether the label is left out on small screens"

  def logo(assigns) do
    ~H"""
    <.link
      id="documents-link"
      navigate={~p"/documents"}
      aria-current={@current? && "page"}
      aria-label={if(@current_user, do: gettext("Documents"), else: "Padocs")}
      class="group flex min-w-0 shrink-0 items-center gap-2 rounded-[3px] text-base-content no-underline"
    >
      <span
        aria-hidden="true"
        class="flex size-7 shrink-0 items-center justify-center rounded-[3px] bg-(--color-brand-bg) font-pixel text-sm uppercase text-(--color-brand-fg) transition-opacity group-hover:opacity-90"
      >
        P
      </span>
      <span
        :if={!@current?}
        aria-hidden="true"
        class={[
          "text-sm font-semibold tracking-tight decoration-dotted underline-offset-4 group-hover:underline",
          @compact? && "max-sm:hidden"
        ]}
      >
        {if(@current_user, do: gettext("Documents"), else: "Padocs")}
      </span>
    </.link>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  The languages of the interface, the current one marked: a choice posts it
  to `PadocsWeb.LocaleController`, which keeps it and reloads the page.
  """
  def locale_switch(assigns) do
    assigns = assign(assigns, :current, Gettext.get_locale(Padocs.Gettext))

    ~H"""
    <.form
      for={%{}}
      id="locale-switch"
      action={~p"/locale"}
      method="post"
      class="flex overflow-hidden rounded-[3px] border border-(--color-border-strong) bg-base-100 font-mono text-xs"
      aria-label={gettext("Language")}
    >
      <button
        :for={{locale, label, name} <- [{"fr", "FR", "Français"}, {"en", "EN", "English"}]}
        id={"locale-#{locale}"}
        type="submit"
        name="locale"
        value={locale}
        lang={locale}
        title={name}
        aria-pressed={to_string(locale == @current)}
        class={[
          "cursor-pointer px-1.5 py-1 font-medium transition-colors",
          if(locale == @current,
            do: "bg-base-300 text-base-content",
            else: "text-base-content/65 hover:bg-base-200 hover:text-base-content"
          )
        ]}
      >
        {label}
      </button>
    </.form>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="relative flex flex-row items-center overflow-hidden rounded-[3px] border border-(--color-border-strong) bg-base-100">
      <div class="absolute h-full w-1/3 bg-base-300 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left] motion-reduce:transition-none" />

      <button
        type="button"
        class="relative flex w-1/3 cursor-pointer p-1.5"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
        aria-pressed="false"
        aria-label={gettext("System theme")}
      >
        <.icon name="hero-computer-desktop-micro" class="size-4" />
      </button>

      <button
        type="button"
        class="relative flex w-1/3 cursor-pointer p-1.5"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
        aria-pressed="false"
        aria-label={gettext("Light theme")}
      >
        <.icon name="hero-sun-micro" class="size-4" />
      </button>

      <button
        type="button"
        class="relative flex w-1/3 cursor-pointer p-1.5"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
        aria-pressed="false"
        aria-label={gettext("Dark theme")}
      >
        <.icon name="hero-moon-micro" class="size-4" />
      </button>
    </div>
    """
  end
end
