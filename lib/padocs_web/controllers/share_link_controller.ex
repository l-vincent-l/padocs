defmodule PadocsWeb.ShareLinkController do
  @moduledoc """
  The link to write a document, `/w/:token` (see ADR 0014 and
  `Padocs.Document.ShareLink`).

  The token is checked first: an unknown one, renewed, removed, or whose
  document is in the trash, is not found (404), signed in or not, and tells
  nothing of the document.

  Signed out, the link is kept in the session (never in the address) and
  the user sent to sign in or register, in whatever way: they come back here
  (see `PadocsWeb.UserAuth.log_in_user/3`).

  Signed in, `GET` changes nothing (a mail scanner may open the link): an
  owner or an editor already goes to the document, anyone else is asked to
  join it. Joining is a `POST` of that page, protected against CSRF.

  No `Referer` leaves these pages: the token would go with it.
  """
  use PadocsWeb, :controller

  alias Padocs.Document

  plug :no_referrer

  def show(conn, %{"token" => token}) do
    case Document.write_link_status(conn.assigns.current_user, token) do
      {:error, :not_found} ->
        unavailable(conn)

      {:ok, _document, :sign_in} ->
        to_sign_in(conn, token)

      {:ok, document, :join} ->
        render(conn, :join,
          document: document,
          token: token,
          page_title: document.title || gettext("Untitled")
        )

      {:ok, document, status} ->
        to_document(conn, document, status)
    end
  end

  def join(conn, %{"token" => token}) do
    case conn.assigns.current_user do
      nil ->
        case Document.get_link(token, :editor) do
          {:ok, _link, _document} -> to_sign_in(conn, token)
          {:error, :not_found} -> unavailable(conn)
        end

      user ->
        case Document.receive_write_link(user, token) do
          {:ok, document, :received} ->
            conn
            |> put_flash(
              :info,
              gettext("You can now edit this document. You will find it in “Shared with me”.")
            )
            |> redirect(to: ~p"/documents/#{document.id}")

          {:ok, document, status} ->
            to_document(conn, document, status)

          {:error, :not_found} ->
            unavailable(conn)
        end
    end
  end

  defp to_sign_in(conn, token) do
    conn
    |> put_session(:return_to, ~p"/w/#{token}")
    |> redirect(to: ~p"/sign-in")
  end

  defp to_document(conn, document, :owner) do
    conn
    |> put_flash(:info, gettext("You own this document"))
    |> redirect(to: ~p"/documents/#{document.id}")
  end

  defp to_document(conn, document, :editor) do
    conn
    |> put_flash(:info, gettext("You can already edit this document"))
    |> redirect(to: ~p"/documents/#{document.id}")
  end

  defp unavailable(conn) do
    conn
    |> put_status(:not_found)
    |> render(:unavailable, page_title: gettext("Link unavailable"))
  end

  defp no_referrer(conn, _opts), do: put_resp_header(conn, "referrer-policy", "no-referrer")
end
