defmodule PadocsWeb.ShareLinkHTML do
  @moduledoc "The pages of `PadocsWeb.ShareLinkController`."
  use PadocsWeb, :html

  alias PadocsWeb.ShareLinkComponents

  # Asked before joining: the document's title, what the link gives, and the
  # button posting the acceptation.
  def join(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user}>
      <section
        id="join-link"
        class="auth-sheet mx-auto mt-8 w-full max-w-md overflow-hidden rounded-[4px] border border-(--color-border-strong) bg-base-100 shadow-sheet"
      >
        <div class="flex flex-col gap-3 px-6 pt-6 pb-5 sm:px-7 sm:pt-7">
          <span class="flex size-9 items-center justify-center rounded-[3px] border border-(--color-border-strong) bg-(--color-surface-subtle)">
            <.icon name="hero-pencil-square" class="size-5 text-primary" />
          </span>
          <h1
            id="join-link-title"
            class="text-xl font-semibold tracking-tight text-balance break-words"
          >
            {@document.title || gettext("Untitled")}
          </h1>
          <p class="text-sm text-base-content/80">
            {gettext("You were invited to edit “%{title}” and its sub-documents.",
              title: @document.title || gettext("Untitled")
            )}
          </p>
          <.form
            for={%{}}
            id="join-link-form"
            action={~p"/w/#{@token}"}
            method="post"
            class="mt-1 flex flex-wrap items-center gap-2"
          >
            <button
              id="join-link-submit"
              type="submit"
              class="btn btn-primary transition-transform active:scale-[0.98]"
            >
              <.icon name="hero-pencil-square" class="size-4" /> {gettext("Join as editor")}
            </button>
            <.link id="join-link-cancel" href={~p"/documents"} class="btn btn-ghost">
              {gettext("Not now")}
            </.link>
          </.form>
        </div>
        <footer class="border-t border-(--color-border) bg-(--color-surface-subtle) px-6 py-3 text-xs text-base-content/70 sm:px-7">
          {gettext("Signed in as %{email}", email: @current_user.email)}
        </footer>
      </section>
    </Layouts.app>
    """
  end

  def unavailable(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user}>
      <ShareLinkComponents.link_unavailable current_user={@current_user} />
    </Layouts.app>
    """
  end
end
