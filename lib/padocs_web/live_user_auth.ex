defmodule PadocsWeb.LiveUserAuth do
  @moduledoc """
  Helpers for authenticating users in LiveViews.
  """

  import Phoenix.Component
  use PadocsWeb, :verified_routes

  def on_mount(:current_user, _params, session, socket) do
    {:cont, assign_new(socket, :current_user, fn -> PadocsWeb.UserAuth.session_user(session) end)}
  end

  def on_mount(:live_user_required, _params, _session, socket) do
    if socket.assigns[:current_user] do
      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/sign-in")}
    end
  end
end
