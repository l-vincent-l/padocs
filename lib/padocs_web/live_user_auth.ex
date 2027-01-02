defmodule PadocsWeb.LiveUserAuth do
  @moduledoc """
  Helpers for authenticating users and enforcing administrator access in
  LiveViews.
  """

  import Phoenix.Component
  use PadocsWeb, :verified_routes
  use Gettext, backend: Padocs.Gettext

  alias Padocs.Accounts
  alias PadocsWeb.UserAuth

  def on_mount(:current_user, _params, session, socket) do
    {:cont, assign_new(socket, :current_user, fn -> UserAuth.session_user(session) end)}
  end

  def on_mount(:live_user_required, _params, _session, socket) do
    if socket.assigns[:current_user] do
      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/sign-in")}
    end
  end

  def on_mount(:admin_required, _params, _session, socket) do
    if Accounts.admin?(socket.assigns[:current_user]) do
      {:cont, socket}
    else
      {:halt,
       socket
       |> Phoenix.LiveView.put_flash(:error, gettext("This page is for administrators."))
       |> Phoenix.LiveView.redirect(to: ~p"/documents")}
    end
  end
end
