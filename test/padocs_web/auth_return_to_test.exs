defmodule PadocsWeb.AuthReturnToTest do
  @moduledoc """
  The page a signed-out user wanted, kept in the session to come back to once
  signed in (`PadocsWeb.ReturnTo`, `PadocsWeb.UserAuth`).
  """
  use PadocsWeb.ConnCase

  alias Padocs.Fixtures
  alias PadocsWeb.{ReturnTo, UserAuth}

  describe "ReturnTo.safe/1" do
    test "keeps the local paths needing an account" do
      for path <- [
            "/documents",
            "/documents?scope=shared",
            "/documents/7c9e6679-7425-40de-944b-e07fc1f90ae7",
            "/w/abc_DEF-123",
            "/confirm_new_user/token"
          ] do
        assert ReturnTo.safe(path) == path
      end
    end

    test "refuses the others" do
      for path <- [
            nil,
            "",
            "https://evil.example.com/documents",
            "//evil.example.com/documents",
            "/\\evil.example.com",
            "documents",
            "/documentsX",
            "/sign-in",
            "/p/token",
            "/documents\r\nSet-Cookie: x",
            42
          ] do
        assert ReturnTo.safe(path) == nil
      end
    end
  end

  describe "signed out" do
    test "a document asked for is kept, then signing in goes back to it", %{conn: conn} do
      user = Fixtures.confirmed_user()
      document = Fixtures.create_document!(user, %{title: "Gardé"})

      conn = get(conn, ~p"/documents/#{document.id}")
      assert redirected_to(conn) == ~p"/sign-in"
      assert get_session(conn, :return_to) == ~p"/documents/#{document.id}"

      conn =
        conn
        |> recycle()
        |> post(~p"/sign-in", %{
          "user" => %{"email" => user.email, "password" => Fixtures.password()}
        })

      assert redirected_to(conn) == ~p"/documents/#{document.id}"
    end

    test "its query is kept too", %{conn: conn} do
      conn = get(conn, ~p"/documents?scope=shared")

      assert get_session(conn, :return_to) == "/documents?scope=shared"
    end

    test "other pages are not kept", %{conn: conn} do
      conn = get(conn, ~p"/sign-in")
      assert get_session(conn, :return_to) == nil

      conn = get(build_conn(), ~p"/p/unknown")
      assert get_session(conn, :return_to) == nil
    end

    test "the sign-in page has no notice without a link to write", %{conn: conn} do
      conn = get(conn, ~p"/documents")
      html = conn |> recycle() |> get(~p"/sign-in") |> html_response(200)

      refute html =~ ~s(id="link-notice")
    end
  end

  test "signed in, nothing is kept", %{conn: conn} do
    conn = conn |> Fixtures.log_in(Fixtures.confirmed_user()) |> get(~p"/documents")

    assert get_session(conn, :return_to) == nil
  end

  describe "log_in_user/3, the end of every way of signing in" do
    setup %{conn: conn} do
      conn =
        conn
        |> Map.replace!(:secret_key_base, PadocsWeb.Endpoint.config(:secret_key_base))
        |> init_test_session(%{})
        |> fetch_flash()
        |> assign(:current_user, nil)

      %{conn: conn, user: Fixtures.confirmed_user()}
    end

    test "goes back to the page kept", %{conn: conn, user: user} do
      conn = conn |> put_session(:return_to, "/w/token") |> UserAuth.log_in_user(user)

      assert redirected_to(conn) == "/w/token"
      assert get_session(conn, :return_to) == nil
    end

    test "not to a page outside", %{conn: conn, user: user} do
      conn =
        conn
        |> put_session(:return_to, "//evil.example.com")
        |> UserAuth.log_in_user(user)

      assert redirected_to(conn) == ~p"/documents"
    end
  end
end
