defmodule PadocsWeb.DashboardAuth do
  @moduledoc """
  Access control for the LiveDashboard (`/admin/dashboard`), both on HTTP
  requests (as a Plug) and on LiveView WebSocket mounts (`on_mount/4`).

  Access is granted in three cases:
  - development (`config :padocs, :dashboard_auth, false`);
  - a signed-in administrator (see `Padocs.Accounts.admin?/1` and ADR 0017);
  - valid HTTP basic auth credentials (`DASHBOARD_USER` / `DASHBOARD_PASSWORD`),
    which store a signed, expiring token bound to those credentials in the
    session so WebSocket mounts verify them without holding the password.
    Rotating either credential or signing out invalidates older sessions.

  Otherwise, HTTP requests receive 404 (or 401 when basic auth credentials are
  configured) and direct WebSocket mounts are halted and redirected to `/`.
  """
  use PadocsWeb, :verified_routes

  import Plug.Conn

  alias Padocs.Accounts

  @behaviour Plug

  @session_key :dashboard_basic_auth
  @token_salt "dashboard_basic_auth"
  # Matches user session lifetime (14 days).
  @max_session_age_seconds 14 * 24 * 60 * 60

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    case credentials() do
      :open ->
        conn

      {:basic, username, password} ->
        allow_admin_or_basic(conn, username, password)

      :none ->
        if Accounts.admin?(conn.assigns[:current_user]) do
          conn
        else
          conn |> send_resp(:not_found, "Not Found") |> halt()
        end
    end
  end

  @doc """
  How `/admin/dashboard` is configured: `:open` (development, where
  `:dashboard_auth` is `false`), `{:basic, username, password}` when HTTP
  basic auth credentials are set, or `:none` (administrators only).
  """
  def credentials do
    case Application.get_env(:padocs, :dashboard_auth) do
      false ->
        :open

      [username: username, password: password]
      when is_binary(username) and username != "" and is_binary(password) and password != "" ->
        {:basic, username, password}

      _missing ->
        :none
    end
  end

  @doc """
  LiveView `on_mount` guard for `live_dashboard`, run after
  `{PadocsWeb.LiveUserAuth, :current_user}`. Re-checks access on WebSocket
  mounts, which bypass the HTTP router plugs.
  """
  def on_mount(:dashboard_access, _params, session, socket) do
    if authorized_session?(socket.assigns[:current_user], session) do
      {:cont, socket}
    else
      # Unreachable unless a client mounts the dashboard WebSocket directly
      # after losing access; redirect cleanly to the home page.
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/")}
    end
  end

  @doc """
  Signs a session token bound to `{username, password}` using a key derived
  from `secret_key_base`.
  """
  def sign_basic_auth_token(username, password)
      when is_binary(username) and is_binary(password) do
    Plug.Crypto.sign(secret_key_base(), @token_salt, credential_digest(username, password))
  end

  @doc """
  Verifies that `token` is a non-expired session token signed for
  `{username, password}`.
  """
  def valid_basic_auth_token?(token, username, password, max_age \\ @max_session_age_seconds)

  def valid_basic_auth_token?(token, username, password, max_age)
      when is_binary(token) and is_binary(username) and is_binary(password) do
    case Plug.Crypto.verify(secret_key_base(), @token_salt, token, max_age: max_age) do
      {:ok, digest} when is_binary(digest) ->
        Plug.Crypto.secure_compare(digest, credential_digest(username, password))

      _ ->
        false
    end
  end

  def valid_basic_auth_token?(_token, _username, _password, _max_age), do: false

  defp allow_admin_or_basic(conn, username, password) do
    if Accounts.admin?(conn.assigns[:current_user]) do
      conn
    else
      case Plug.BasicAuth.basic_auth(conn, username: username, password: password) do
        %{halted: true} = conn ->
          conn

        conn ->
          put_session(conn, @session_key, sign_basic_auth_token(username, password))
      end
    end
  end

  defp authorized_session?(current_user, session) do
    case credentials() do
      :open ->
        true

      {:basic, username, password} ->
        Accounts.admin?(current_user) or
          valid_basic_auth_token?(session["dashboard_basic_auth"], username, password)

      :none ->
        Accounts.admin?(current_user)
    end
  end

  # Length-prefixed encoding avoids delimiter collisions and is stable across
  # OTP releases.
  defp credential_digest(username, password) do
    payload = [
      Integer.to_string(byte_size(username)),
      ":",
      username,
      ":",
      Integer.to_string(byte_size(password)),
      ":",
      password
    ]

    :crypto.hash(:sha256, payload) |> Base.url_encode64(padding: false)
  end

  defp secret_key_base, do: PadocsWeb.Endpoint.config(:secret_key_base)
end
