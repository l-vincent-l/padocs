defmodule PadocsWeb.DashboardAuthTest do
  # changes the application env (:dashboard_auth, :admin_emails)
  use PadocsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Padocs.Fixtures
  alias PadocsWeb.{DashboardAuth, LiveUserAuth}

  setup do
    previous = Application.get_env(:padocs, :dashboard_auth)
    on_exit(fn -> Application.put_env(:padocs, :dashboard_auth, previous) end)
    :ok
  end

  defp put_credentials(username, password) do
    Application.put_env(:padocs, :dashboard_auth, username: username, password: password)
  end

  defp mount_dashboard(session) do
    socket = %Phoenix.LiveView.Socket{}

    with {:cont, socket} <- LiveUserAuth.on_mount(:current_user, %{}, session, socket) do
      DashboardAuth.on_mount(:dashboard_access, %{}, session, socket)
    end
  end

  describe "DashboardAuth.credentials/0" do
    test "returns :open, {:basic, user, pass}, or :none" do
      put_credentials("admin", "secret")
      assert DashboardAuth.credentials() == {:basic, "admin", "secret"}

      put_credentials("admin", "")
      assert DashboardAuth.credentials() == :none

      put_credentials(nil, nil)
      assert DashboardAuth.credentials() == :none

      Application.put_env(:padocs, :dashboard_auth, false)
      assert DashboardAuth.credentials() == :open
    end
  end

  test "is not found without credentials configured", %{conn: conn} do
    put_credentials(nil, nil)
    assert get(conn, "/admin/dashboard").status == 404
  end

  test "asks for the credentials", %{conn: conn} do
    put_credentials("admin", "secret")
    assert get(conn, "/admin/dashboard").status == 401
  end

  test "rejects wrong credentials", %{conn: conn} do
    put_credentials("admin", "secret")

    for {user, pass} <- [{"admin", "wrong"}, {"other", "secret"}] do
      conn =
        conn
        |> put_req_header("authorization", Plug.BasicAuth.encode_basic_auth(user, pass))
        |> get("/admin/dashboard")

      assert conn.status == 401
    end
  end

  test "opens with the credentials and stores a signed session token without the password", %{
    conn: conn
  } do
    put_credentials("admin", "secret")

    conn =
      conn
      |> put_req_header("authorization", Plug.BasicAuth.encode_basic_auth("admin", "secret"))
      |> get("/admin/dashboard")

    assert redirected_to(conn) =~ "/admin/dashboard/home"

    token = get_session(conn, :dashboard_basic_auth)
    assert is_binary(token)
    refute token =~ "secret"
    assert DashboardAuth.valid_basic_auth_token?(token, "admin", "secret")
  end

  test "opens for a signed-in confirmed administrator without basic auth credentials", %{
    conn: conn
  } do
    Application.put_env(:padocs, :dashboard_auth, nil)
    admin = Fixtures.admin_user("admin@example.org")

    conn = conn |> Fixtures.log_in(admin) |> get("/admin/dashboard")
    assert redirected_to(conn) =~ "/admin/dashboard/home"
  end

  test "opens for a signed-in administrator without prompting even when basic auth is configured",
       %{conn: conn} do
    put_credentials("ops", "secret")
    admin = Fixtures.admin_user("admin@example.org")

    conn = conn |> Fixtures.log_in(admin) |> get("/admin/dashboard")
    assert redirected_to(conn) =~ "/admin/dashboard/home"
  end

  test "rejects a signed-in non-admin or unconfirmed administrator", %{conn: conn} do
    unconfirmed = Fixtures.register_user("pending@example.org")
    other = Fixtures.confirmed_user("other@example.org")
    Fixtures.put_admin_emails("pending@example.org")

    Application.put_env(:padocs, :dashboard_auth, nil)
    assert conn |> Fixtures.log_in(other) |> get("/admin/dashboard") |> Map.get(:status) == 404

    assert build_conn()
           |> Fixtures.log_in(unconfirmed)
           |> get("/admin/dashboard")
           |> Map.get(:status) == 404

    put_credentials("ops", "secret")

    assert build_conn()
           |> Fixtures.log_in(other)
           |> get("/admin/dashboard")
           |> Map.get(:status) == 401

    assert build_conn()
           |> Fixtures.log_in(unconfirmed)
           |> get("/admin/dashboard")
           |> Map.get(:status) == 401
  end

  test "revokes dashboard access when the address is removed from ADMIN_EMAILS", %{conn: conn} do
    Application.put_env(:padocs, :dashboard_auth, nil)
    admin = Fixtures.admin_user("admin@example.org")
    admin_conn = Fixtures.log_in(conn, admin)

    assert redirected_to(get(admin_conn, "/admin/dashboard")) =~ "/admin/dashboard/home"

    Fixtures.put_admin_emails(nil)
    assert get(admin_conn, "/admin/dashboard").status == 404

    put_credentials("ops", "secret")
    assert get(admin_conn, "/admin/dashboard").status == 401
  end

  test "mounts the LiveDashboard LiveView over WebSocket for a confirmed admin without basic auth",
       %{conn: conn} do
    Application.put_env(:padocs, :dashboard_auth, nil)
    admin = Fixtures.admin_user("admin@example.org")

    assert {:ok, _view, _html} =
             conn |> Fixtures.log_in(admin) |> live("/admin/dashboard/home")
  end

  test "signing out clears the basic auth session token", %{conn: conn} do
    put_credentials("ops", "secret")
    user = Fixtures.confirmed_user("member@example.org")

    conn =
      conn
      |> Fixtures.log_in(user)
      |> put_req_header("authorization", Plug.BasicAuth.encode_basic_auth("ops", "secret"))
      |> get("/admin/dashboard")

    assert is_binary(get_session(conn, :dashboard_basic_auth))
    assert {:cont, _socket} = mount_dashboard(get_session(conn))

    conn = conn |> recycle() |> delete(~p"/sign-out")
    assert get_session(conn, :dashboard_basic_auth) == nil
    assert {:halt, _socket} = mount_dashboard(get_session(conn))
  end

  describe "DashboardAuth.on_mount(:dashboard_access, ...)" do
    test "allows a confirmed administrator and halts a non-admin when dashboard_auth is nil" do
      Application.put_env(:padocs, :dashboard_auth, nil)
      admin = Fixtures.admin_user("admin@example.org")
      other = Fixtures.confirmed_user("other@example.org")

      admin_token = Padocs.Accounts.generate_user_session_token(admin)
      other_token = Padocs.Accounts.generate_user_session_token(other)

      assert {:cont, _socket} = mount_dashboard(%{"user_token" => admin_token})

      assert {:halt, %Phoenix.LiveView.Socket{redirected: {:redirect, %{to: "/"}}}} =
               mount_dashboard(%{"user_token" => other_token})
    end

    test "allows a confirmed administrator without basic auth token when basic auth is configured" do
      put_credentials("ops", "secret")
      admin = Fixtures.admin_user("admin@example.org")
      token = Padocs.Accounts.generate_user_session_token(admin)

      assert {:cont, _socket} = mount_dashboard(%{"user_token" => token})
    end

    test "halts a revoked ex-admin without basic auth token even when basic auth is configured" do
      put_credentials("ops", "secret")
      ex_admin = Fixtures.confirmed_user("ex-admin@example.org")
      Fixtures.put_admin_emails(nil)
      token = Padocs.Accounts.generate_user_session_token(ex_admin)

      assert {:halt, %Phoenix.LiveView.Socket{redirected: {:redirect, %{to: "/"}}}} =
               mount_dashboard(%{"user_token" => token})
    end

    test "allows a valid basic auth session token and rejects rotated or removed credentials" do
      put_credentials("ops", "secret-v1")
      token = DashboardAuth.sign_basic_auth_token("ops", "secret-v1")

      assert {:cont, _socket} = mount_dashboard(%{"dashboard_basic_auth" => token})

      put_credentials("ops", "secret-v2")

      assert {:halt, %Phoenix.LiveView.Socket{redirected: {:redirect, %{to: "/"}}}} =
               mount_dashboard(%{"dashboard_basic_auth" => token})

      put_credentials(nil, nil)

      assert {:halt, %Phoenix.LiveView.Socket{redirected: {:redirect, %{to: "/"}}}} =
               mount_dashboard(%{"dashboard_basic_auth" => token})
    end

    test "allows when dashboard_auth is false (development)" do
      Application.put_env(:padocs, :dashboard_auth, false)
      assert {:cont, _socket} = mount_dashboard(%{})
    end
  end
end
