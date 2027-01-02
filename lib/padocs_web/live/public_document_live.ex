defmodule PadocsWeb.PublicDocumentLive do
  @moduledoc """
  A document opened by its link to read (`/p/:token`, see
  `Padocs.Document.enable_link/3`): anyone reads it, live, without an
  account, but not its sub-documents. A signed-in user who can read it
  through a role is sent to its usual page; one who cannot may save the link
  among "Shared with me" (see `Padocs.Document.save_read_link/2`), which
  gives no role: they still read it here.

  Its editor joins the document's channel with the token, read-only (see
  `PadocsWeb.YDocRoomChannel`). When the link is renewed or removed
  (`{:access_reloaded, id}`), or the document deleted, the page says so and
  the channel is left.
  """
  use PadocsWeb, :live_view

  alias Padocs.Document
  alias Padocs.Document.YPersistence
  alias PadocsWeb.ShareLinkComponents

  @max_reload_retries 3
  @reload_retry_ms 200

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} full_width>
      <link phx-track-static rel="stylesheet" href={~p"/assets/js/blocknote.css"} />
      <%= if @document do %>
        <div class="doc-stage flex min-h-[calc(100dvh-3rem)] flex-col">
          <article id="public-document" class="doc-sheet flex flex-1 flex-col">
            <div class="document-header mx-auto w-full max-w-(--reading-width) px-4 pt-7 sm:px-[54px] sm:pt-10">
              <div class="flex flex-wrap items-center justify-between gap-2">
                <p
                  id="public-badge"
                  class="inline-flex items-center gap-1.5 rounded-[2px] border border-(--color-border) bg-(--color-surface-subtle) px-2 py-0.5 font-mono text-[11px] text-base-content/70"
                >
                  <.icon name="hero-globe-alt" class="size-3.5" /> {gettext(
                    "Read only, by a public link"
                  )}
                </p>
                <%!-- Signed in without a role: the link kept among "Shared
                     with me", or taken out of it --%>
                <%= if @current_user do %>
                  <button
                    :if={!@saved?}
                    id="public-save"
                    type="button"
                    phx-click="save_link"
                    phx-disable-with={gettext("Saving…")}
                    class="btn btn-xs gap-1 transition-colors hover:border-primary hover:bg-primary hover:text-primary-content"
                  >
                    <.icon name="hero-bookmark" class="size-3.5" />
                    {gettext("Save to “Shared with me”")}
                  </button>
                  <button
                    :if={@saved?}
                    id="public-unsave"
                    type="button"
                    phx-click="unsave_link"
                    class="btn btn-ghost btn-xs gap-1"
                  >
                    <.icon name="hero-bookmark-slash" class="size-3.5" />
                    {gettext("Remove from “Shared with me”")}
                  </button>
                <% end %>
              </div>
              <h1
                id="public-title"
                class="mt-3 text-[26px] font-semibold leading-tight tracking-tight break-words text-(--color-document) sm:text-[34px]"
              >
                {@document.title || gettext("Untitled")}
              </h1>
              <hr class="mt-4 mb-2 border-t border-(--color-border)" />
            </div>
            <%!-- Managed by the DocumentEditor hook (see DocumentLive): LiveView
                 must not touch it. The token lets its channel join read-only;
                 nothing is kept in the browser. --%>
            <div
              id={"public-editor-#{@document.id}"}
              class="flex-1 w-full pb-16"
              phx-hook="DocumentEditor"
              phx-update="ignore"
              data-document-id={@document.id}
              data-public-token={@token}
              data-user-id="public"
              data-user-name={gettext("Anonymous reader")}
              data-editable="false"
            >
              <div
                data-skeleton
                role="status"
                aria-label={gettext("Loading the document")}
                class="mx-auto flex w-full max-w-(--reading-width) flex-col gap-3 px-4 py-4 motion-safe:animate-pulse sm:px-[54px]"
              >
                <div class="h-4 w-3/4 rounded-[2px] bg-base-300"></div>
                <div class="h-4 w-full rounded-[2px] bg-base-300"></div>
                <div class="h-4 w-5/6 rounded-[2px] bg-base-300"></div>
                <div class="h-4 w-2/5 rounded-[2px] bg-base-300"></div>
              </div>
              <div data-editor hidden></div>
            </div>
          </article>
        </div>
      <% else %>
        <div class="px-4">
          <ShareLinkComponents.link_unavailable current_user={@current_user} />
        </div>
      <% end %>
    </Layouts.app>
    """
  end

  def mount(%{"token" => token}, _session, socket) do
    with {:ok, document} <- Document.get_public_document(token) do
      if member?(document, socket.assigns.current_user) do
        {:ok, push_navigate(socket, to: ~p"/documents/#{document.id}")}
      else
        if connected?(socket) do
          Phoenix.PubSub.subscribe(Padocs.PubSub, YPersistence.topic(document.id))
          Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(document.id))
          Phoenix.PubSub.subscribe(Padocs.PubSub, Document.public_topic(document.id))
        end

        user = socket.assigns.current_user

        {:ok,
         assign(socket,
           document: document,
           token: token,
           saved?: user != nil and Document.saved_read_link?(user, token),
           page_title: document.title || gettext("Untitled")
         )}
      end
    else
      {:error, :not_found} -> {:ok, unavailable(socket)}
    end
  end

  defp member?(_document, nil), do: false
  defp member?(document, user), do: match?({:ok, _}, Document.get_document(user, document.id))

  defp unavailable(socket) do
    if connected?(socket) and is_map(socket.assigns[:document]) do
      id = socket.assigns.document.id
      Phoenix.PubSub.unsubscribe(Padocs.PubSub, YPersistence.topic(id))
      Phoenix.PubSub.unsubscribe(Padocs.PubSub, Document.members_topic(id))
      Phoenix.PubSub.unsubscribe(Padocs.PubSub, Document.public_topic(id))
    end

    assign(socket,
      document: nil,
      token: nil,
      saved?: false,
      page_title: gettext("Link unavailable")
    )
  end

  # The names of the comments' authors: not their email addresses, which
  # the public does not see.
  def handle_event("resolve_users", %{"ids" => ids}, socket) when is_list(ids) do
    {:reply, %{users: Enum.map(ids, &%{id: &1, username: gettext("Member"), avatarUrl: ""})},
     socket}
  end

  # Saved among "Shared with me", without any role: the document is still
  # read here, by the link.
  def handle_event(
        "save_link",
        _params,
        %{assigns: %{current_user: %{} = user, token: token}} = socket
      )
      when is_binary(token) do
    case Document.save_read_link(user, token) do
      {:ok, _document} ->
        {:noreply,
         socket
         |> assign(saved?: true)
         |> put_flash(:info, gettext("Saved to “Shared with me”"))}

      {:error, _} ->
        {:noreply, unavailable(socket)}
    end
  end

  def handle_event(
        "unsave_link",
        _params,
        %{assigns: %{current_user: %{} = user, token: token}} = socket
      )
      when is_binary(token) do
    :ok = Document.unsave_read_link(user, token)

    {:noreply,
     socket
     |> assign(saved?: false)
     |> put_flash(:info, gettext("Removed from “Shared with me”"))}
  end

  # Not offered here: exports and versions belong to DocumentLive.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # The link renewed or removed, put in the trash, or deleted while empty.
  def handle_info({:access_reloaded, id}, %{assigns: %{document: %{id: id}}} = socket) do
    {:noreply, reload_public_document(socket, id, socket.assigns.token, @max_reload_retries)}
  end

  def handle_info({:document_deleted, id}, %{assigns: %{document: %{id: id}}} = socket),
    do: {:noreply, unavailable(socket)}

  def handle_info(
        {event, id, _at, _title},
        %{assigns: %{document: %{id: id}}} = socket
      )
      when event in [:document_updated, :document_renamed] do
    # Re-read the document as the single source of truth so delayed renames and
    # automatic dated titles on body saves can never overwrite each other out of order.
    {:noreply, reload_public_document(socket, id, socket.assigns.token, @max_reload_retries)}
  end

  def handle_info(
        {:reload_public_document, id, token, retries_left},
        %{assigns: %{document: %{id: id}, token: token}} = socket
      ) do
    {:noreply, reload_public_document(socket, id, token, retries_left)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp reload_public_document(socket, id, token, retries_left) do
    case Document.get_public_document(token) do
      {:ok, document} -> put_title(socket, document.title, document.updated_at)
      {:error, :not_found} -> unavailable(socket)
    end
  rescue
    DBConnection.ConnectionError ->
      if retries_left > 0 do
        Process.send_after(
          self(),
          {:reload_public_document, id, token, retries_left - 1},
          @reload_retry_ms
        )
      end

      socket
  end

  defp put_title(socket, title, at) do
    assign(socket,
      document: %{socket.assigns.document | title: title, updated_at: at},
      page_title: title || gettext("Untitled")
    )
  end
end
