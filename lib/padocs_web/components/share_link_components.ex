defmodule PadocsWeb.ShareLinkComponents do
  @moduledoc """
  What the pages of the links sharing a document show alike (see ADR 0014):
  the link to read (`PadocsWeb.PublicDocumentLive`) and the link to write
  (`PadocsWeb.ShareLinkController`).
  """
  use PadocsWeb, :html

  @doc """
  A link that leads to no document: unknown, renewed, removed, or its
  document in the trash. It does not tell which, nor which document.
  Signed out, the way to sign in.
  """
  attr :current_user, :map, default: nil

  def link_unavailable(assigns) do
    ~H"""
    <section
      id="link-unavailable"
      class="mx-auto mt-20 max-w-md rounded-[4px] border border-(--color-border-strong) bg-base-100 p-6 shadow-sheet"
    >
      <.icon name="hero-link-slash" class="size-6 text-base-content/70" />
      <h1 class="mt-3 text-lg font-semibold">{gettext("This link leads to no document")}</h1>
      <p class="mt-1 text-sm text-base-content/70">
        {gettext("Its owner may have disabled or replaced it, or the document was deleted.")}
      </p>
      <.link
        :if={!@current_user}
        id="link-unavailable-sign-in"
        href={~p"/sign-in"}
        class="btn btn-primary btn-sm mt-4"
      >
        {gettext("Sign in")}
      </.link>
      <.link
        :if={@current_user}
        id="link-unavailable-documents"
        href={~p"/documents"}
        class="btn btn-sm mt-4"
      >
        {gettext("Back to the documents")}
      </.link>
    </section>
    """
  end
end
