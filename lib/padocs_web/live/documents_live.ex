defmodule PadocsWeb.DocumentsLive do
  @moduledoc """
  The list of the documents, at /documents: where signing in leads, and where
  the document's page goes back to ("Documents" at the start of its bar).

  Its body is the search (`PadocsWeb.SearchModal` as a page): the recent
  documents first, the user's own, those shared with them and the trash as
  filters, the tags, and the search through the titles and the text. A
  document is opened from it, or created ("New document").

  `?scope=own` (resp. `shared`, `trash`, `recent`) opens it on that filter;
  `?search=trash`, the address the messages about the trash give, too;
  `?tag=<id>`, on the documents carrying that tag (a tag of a document,
  clicked there).
  """
  use PadocsWeb, :live_view

  alias Padocs.Document

  @scopes ~w(recent own shared trash)

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} wide documents_page>
      <div class="mb-5 flex flex-wrap items-end justify-between gap-3">
        <h1 id="documents-title" class="text-2xl font-semibold tracking-tight">
          {gettext("Documents")}
        </h1>
        <button
          id="documents-new"
          type="button"
          phx-click="new_document"
          class="btn btn-primary btn-sm"
        >
          <.icon name="hero-plus-micro" class="size-4" />
          {gettext("New document")}
        </button>
      </div>
      <.live_component
        module={PadocsWeb.SearchModal}
        id="documents-search"
        layout={:page}
        user={@current_user}
        initial_scope={@scope}
        initial_tag={@tag}
      />
    </Layouts.app>
    """
  end

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: gettext("Documents"))}

  # The filter is only read on the way in: the search keeps the one picked
  # afterwards.
  def handle_params(params, _uri, socket) do
    scope =
      case params do
        %{"scope" => scope} when scope in @scopes -> String.to_existing_atom(scope)
        %{"search" => "trash"} -> :trash
        _ -> nil
      end

    # Looked up among those the user can see, the id coming from the address
    tag =
      with %{"tag" => id} <- params do
        Enum.find(Document.visible_tags(socket.assigns.current_user), &(&1.id == id))
      else
        _ -> nil
      end

    {:noreply, assign(socket, scope: scope, tag: tag)}
  end

  # Empty, it is deleted when its page is left (see YPersistence).
  def handle_event("new_document", _params, socket) do
    {:ok, document} = Document.create_document(socket.assigns.current_user)
    {:noreply, push_navigate(socket, to: ~p"/documents/#{document.id}")}
  end

  # Restored from the trash (see SearchModal), whose message only the page
  # can show.
  def handle_info({:document_restored, message}, socket),
    do: {:noreply, put_flash(socket, :info, message)}
end
