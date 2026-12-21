defmodule PadocsWeb.PublicDocumentLive do
  @moduledoc """
  A document opened by its public link (`/p/:token`, see
  `Padocs.Document.enable_public_link/2`): anyone reads it, live, without an
  account, but not its sub-documents. A signed-in user who can read it is
  sent to its usual page.

  Its editor joins the document's channel with the token, read-only (see
  `PadocsWeb.YDocRoomChannel`). When the link is changed or removed, or the
  document deleted, the page says so and the channel is left.
  """
  use PadocsWeb, :live_view

  alias Padocs.Document
  alias Padocs.Document.YPersistence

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
              <p
                id="public-badge"
                class="inline-flex items-center gap-1.5 rounded-[2px] border border-(--color-border) bg-(--color-surface-subtle) px-2 py-0.5 font-mono text-[11px] text-base-content/70"
              >
                <.icon name="hero-globe-alt" class="size-3.5" /> {gettext(
                  "Read only, by a public link"
                )}
              </p>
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
        <section
          id="public-unavailable"
          class="mx-auto mt-20 max-w-md rounded-[4px] border border-(--color-border-strong) bg-base-100 p-6 shadow-sheet"
        >
          <.icon name="hero-link-slash" class="size-6 text-base-content/70" />
          <h1 class="mt-3 text-lg font-semibold">{gettext("This link leads to no document")}</h1>
          <p class="mt-1 text-sm text-base-content/70">
            {gettext("Its owner may have disabled or replaced it, or the document was deleted.")}
          </p>
          <.link
            :if={!@current_user}
            id="public-sign-in"
            navigate={~p"/sign-in"}
            class="btn btn-primary btn-sm mt-4"
          >
            {gettext("Sign in")}
          </.link>
        </section>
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

        {:ok,
         assign(socket,
           document: document,
           token: token,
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

    assign(socket, document: nil, token: nil, page_title: gettext("Link unavailable"))
  end

  # The names of the comments' authors: not their email addresses, which
  # the public does not see.
  def handle_event("resolve_users", %{"ids" => ids}, socket) when is_list(ids) do
    {:reply, %{users: Enum.map(ids, &%{id: &1, username: gettext("Member"), avatarUrl: ""})},
     socket}
  end

  # Not offered here: exports and versions belong to DocumentLive.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def handle_info({:public_link_changed, id, token}, %{assigns: %{document: %{id: id}}} = socket) do
    if token == socket.assigns.token,
      do: {:noreply, socket},
      else: {:noreply, unavailable(socket)}
  end

  # Put in the trash, or deleted while empty.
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
