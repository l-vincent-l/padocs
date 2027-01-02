defmodule PadocsWeb.AdminLiveTest do
  # mutates Application env (:admin_emails)
  use PadocsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Padocs.Fixtures

  test "signed out, redirects to sign-in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/admin")
  end

  test "signed in non-admin is redirected to /documents with a translated error flash", %{
    conn: conn
  } do
    user = Fixtures.confirmed_user("member@example.org")
    Fixtures.put_admin_emails("admin@example.org")

    assert {:error, {:redirect, %{to: "/documents", flash: %{"error" => error}}}} =
             conn |> Fixtures.log_in(user) |> live(~p"/admin")

    assert error =~ "administrateurs"
  end

  test "unconfirmed user listed in ADMIN_EMAILS is redirected to /documents", %{conn: conn} do
    unconfirmed = Fixtures.register_user("pending@example.org")
    Fixtures.put_admin_emails("pending@example.org")

    assert {:error, {:redirect, %{to: "/documents", flash: %{"error" => _}}}} =
             conn |> Fixtures.log_in(unconfirmed) |> live(~p"/admin")
  end

  test "confirmed administrator sees configured addresses, statuses, and LiveDashboard link", %{
    conn: conn
  } do
    admin = Fixtures.confirmed_user("admin@example.org")
    Fixtures.register_user("pending@example.org")
    Fixtures.put_admin_emails("admin@example.org, pending@example.org, missing@example.org")

    {:ok, view, _html} = conn |> Fixtures.log_in(admin) |> live(~p"/admin")

    assert page_title(view) =~ "Administration"
    assert has_element?(view, "#admin")
    assert has_element?(view, "#admin-back[href='/preferences']")
    assert has_element?(view, "#admin-administrators")

    assert has_element?(view, "#admin-accounts > li", "admin@example.org")
    assert has_element?(view, "#admin-accounts > li [data-current-user]")
    assert has_element?(view, "#admin-accounts > li [data-status=confirmed]")

    assert has_element?(view, "#admin-accounts > li", "pending@example.org")
    assert has_element?(view, "#admin-accounts > li [data-status=unconfirmed]")

    assert has_element?(view, "#admin-accounts > li", "missing@example.org")
    assert has_element?(view, "#admin-accounts > li [data-status=none]")

    # Full HTTP link (not LiveView navigate) because LiveDashboard uses its own live_session
    assert has_element?(view, "#admin-tools #admin-dashboard-link[href='/admin/dashboard']")
    refute has_element?(view, "#admin-dashboard-link[data-phx-link='redirect']")
  end

  test "closes at the next mount once the address leaves ADMIN_EMAILS", %{conn: conn} do
    admin = Fixtures.admin_user("admin@example.org")
    conn = Fixtures.log_in(conn, admin)
    {:ok, _view, _html} = live(conn, ~p"/admin")

    Fixtures.put_admin_emails("")

    assert {:error, {:redirect, %{to: "/documents"}}} = live(conn, ~p"/admin")
  end
end
