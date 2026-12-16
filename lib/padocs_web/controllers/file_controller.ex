defmodule PadocsWeb.FileController do
  @moduledoc """
  The files of the documents (see `Padocs.Files`):

    * `POST /documents/:id/files` - an image pasted or dropped in the editor
      of a document the user can write (BlockNote's `uploadFile`);
    * `POST /files` - an image of a Word file being imported, before its
      document exists (see `Padocs.Document.import_document/4`);
    * `POST /files/copy` - an image an imported file links to, on another
      site, copied by the server (see `Padocs.Files.copy/3`): its URL as the
      request's body;
    * `GET /files/:id` - a file, to whoever can read it: sent from the local
      folder or read from a Bunny Storage zone, or by a redirect to a signed
      URL of the S3 bucket.

  An upload is the raw bytes of the file as the request's body (the browser's
  `fetch(url, {method: "POST", body: file})`), with the CSRF token in the
  `x-csrf-token` header; the reply is `{"id", "url"}`.
  """
  use PadocsWeb, :controller

  alias Padocs.Files

  def create(%{assigns: %{current_user: nil}} = conn, _params),
    do: conn |> put_status(:unauthorized) |> json(%{error: "unauthorized"})

  def create(conn, params) do
    with {:ok, data, conn} <- read_file(conn),
         {:ok, file} <- Files.upload(conn.assigns.current_user, params["id"], data) do
      conn |> put_status(:created) |> json(%{id: file.id, url: Files.url(file.id)})
    else
      {:error, reason, conn} -> error(conn, reason)
      {:error, reason} -> error(conn, reason)
    end
  end

  def copy(%{assigns: %{current_user: nil}} = conn, _params),
    do: conn |> put_status(:unauthorized) |> json(%{error: "unauthorized"})

  def copy(conn, _params) do
    with {:ok, url, conn} <- read_url(conn),
         {:ok, file} <- Files.copy(conn.assigns.current_user, url, fetch_options()) do
      conn |> put_status(:created) |> json(%{id: file.id, url: Files.url(file.id)})
    else
      {:error, reason, conn} -> error(conn, reason)
      {:error, reason} -> error(conn, reason)
    end
  end

  defp read_url(conn) do
    case read_body(conn, length: 4096) do
      {:ok, url, conn} -> {:ok, url, conn}
      {:more, _partial, conn} -> {:error, :invalid_url, conn}
      {:error, _reason} -> {:error, :unreadable, conn}
    end
  end

  # For the tests, which serve the images from the loopback
  defp fetch_options, do: Application.get_env(:padocs, SafeFetch, [])

  # The body, at most one byte more than a file may have, to tell it is too
  # large.
  defp read_file(conn) do
    case read_body(conn, length: Files.max_bytes() + 1, read_length: 1_000_000) do
      {:ok, data, conn} -> {:ok, data, conn}
      {:more, _partial, conn} -> {:error, :too_large, conn}
      {:error, _reason} -> {:error, :unreadable, conn}
    end
  end

  defp error(conn, reason) do
    status =
      case reason do
        :forbidden ->
          :forbidden

        :too_large ->
          :request_entity_too_large

        :too_many_pending ->
          :too_many_requests

        :unsupported_type ->
          :unsupported_media_type

        :storage ->
          :service_unavailable

        # the site of an image to copy
        reason when reason in [:forbidden_address, :invalid_url, :insecure_credentials] ->
          :unprocessable_entity

        reason when reason in [:unreachable, :timeout, :too_many_redirects] ->
          :bad_gateway

        {:http_status, _} ->
          :bad_gateway

        _ ->
          :bad_request
      end

    conn |> put_status(status) |> json(%{error: error_name(reason)})
  end

  defp error_name({:http_status, status}), do: "http_#{status}"
  defp error_name(reason), do: to_string(reason)

  def show(conn, %{"id" => id}) do
    case Files.get_readable(conn.assigns.current_user, id) do
      {:ok, file} -> send_stored(conn, file)
      {:error, :not_found} -> conn |> put_status(:not_found) |> text(gettext("File not found"))
    end
  end

  # A file's bytes never change: it is cached, but only by the browser, as
  # its access may be withdrawn. Shown as an image, never run as a page.
  defp send_stored(conn, file) do
    etag = ~s("#{file.id}")

    case Files.serve(file) do
      {:path, path} ->
        cond do
          not File.regular?(path) ->
            conn |> put_status(:service_unavailable) |> text(gettext("File unavailable"))

          etag_matches?(conn, etag) ->
            conn |> put_image_headers(file, etag) |> send_resp(:not_modified, "")

          true ->
            conn |> put_image_headers(file, etag) |> send_file(200, path)
        end

      :read ->
        if etag_matches?(conn, etag) do
          conn |> put_image_headers(file, etag) |> send_resp(:not_modified, "")
        else
          case Files.read(file) do
            {:ok, data} ->
              conn |> put_image_headers(file, etag) |> send_resp(200, data)

            {:error, _reason} ->
              conn |> put_status(:service_unavailable) |> text(gettext("File unavailable"))
          end
        end

      {:url, url} ->
        conn
        # shorter than the signed URL's validity
        |> put_resp_header("cache-control", "private, max-age=240")
        |> redirect(external: url)
    end
  end

  # RFC 9110 §13.1.2: If-None-Match is a comma-separated list of entity-tags
  # (weak comparison applies to GET/HEAD) or `*`. Commas inside quoted
  # opaque-tags are part of the tag and must not split it.
  defp etag_matches?(conn, etag) do
    conn
    |> get_req_header("if-none-match")
    |> Enum.flat_map(&split_etags/1)
    |> Enum.any?(fn candidate ->
      candidate == "*" or candidate == etag or candidate == "W/#{etag}"
    end)
  end

  defp split_etags(header), do: split_etags(header, false, "", [])

  defp split_etags(<<>>, _in_quotes, current, acc) do
    acc =
      case String.trim(current) do
        "" -> acc
        trimmed -> [trimmed | acc]
      end

    Enum.reverse(acc)
  end

  defp split_etags(<<"\"", rest::binary>>, in_quotes, current, acc),
    do: split_etags(rest, not in_quotes, current <> "\"", acc)

  defp split_etags(<<",", rest::binary>>, false, current, acc) do
    acc =
      case String.trim(current) do
        "" -> acc
        trimmed -> [trimmed | acc]
      end

    split_etags(rest, false, "", acc)
  end

  defp split_etags(<<byte, rest::binary>>, in_quotes, current, acc),
    do: split_etags(rest, in_quotes, <<current::binary, byte>>, acc)

  defp put_image_headers(conn, file, etag) do
    conn
    |> put_resp_content_type(file.content_type, nil)
    |> put_resp_header("etag", etag)
    |> put_resp_header("cache-control", "private, max-age=86400, immutable")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("content-security-policy", "default-src 'none'; sandbox")
  end
end
