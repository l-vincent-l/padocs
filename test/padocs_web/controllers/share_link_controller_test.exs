defmodule PadocsWeb.ShareLinkControllerTest do
  @moduledoc "The link to write a document, `/w/:token` (see ADR 0014)."
  use PadocsWeb.ConnCase

  alias Padocs.{Accounts, Document, Fixtures}
  alias Padocs.Document.ReceivedLink
  alias Padocs.SqliteRepo, as: Repo

  setup do
    owner = Fixtures.confirmed_user()
    document = Fixtures.create_document!(owner, %{title: "Feuille de route"})
    %{owner: owner, document: document, token: Fixtures.write_link!(owner, document)}
  end

  defp receptions, do: Repo.aggregate(ReceivedLink, :count)

  defp signed_in_user(conn) do
    with token when is_binary(token) <- get_session(conn, :user_token),
         {user, _} <- Accounts.get_user_by_session_token(token),
         do: user
  end

  # The token of the link to `path` in an email sent.
  defp link_token(path) do
    receive do
      {:email, email} ->
        case Regex.run(~r{#{path}/([\w-]+)}, email.html_body) do
          [_, token] -> token
          nil -> link_token(path)
        end
    after
      0 -> flunk("no email with a link to #{path}")
    end
  end

  describe "an invalid link" do
    test "is not found, signed out, without going to sign in", %{conn: conn} do
      conn = get(conn, ~p"/w/unknown")

      assert html = html_response(conn, 404)
      assert html =~ ~s(id="link-unavailable")
      assert get_session(conn, :return_to) == nil
      assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
    end

    test "is not found, signed in", %{conn: conn} do
      conn = conn |> Fixtures.log_in(Fixtures.confirmed_user()) |> get(~p"/w/unknown")

      assert html_response(conn, 404) =~ ~s(id="link-unavailable")
    end

    test "the token of the link to read is not one to write", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      read = Fixtures.read_link!(owner, document)
      user = Fixtures.confirmed_user()

      assert html_response(get(conn, ~p"/w/#{read}"), 404)
      assert html_response(conn |> Fixtures.log_in(user) |> get(~p"/w/#{read}"), 404)
      assert html_response(conn |> Fixtures.log_in(user) |> post(~p"/w/#{read}"), 404)
      assert receptions() == 0
    end

    test "renewed, removed, or in the trash, it is not found", %{
      conn: conn,
      owner: owner,
      document: document,
      token: token
    } do
      user = Fixtures.confirmed_user()
      new = Fixtures.write_link!(owner, document)
      assert html_response(conn |> Fixtures.log_in(user) |> get(~p"/w/#{token}"), 404)

      :ok = Document.trash_document(owner, document.id)
      assert html_response(conn |> Fixtures.log_in(user) |> get(~p"/w/#{new}"), 404)
      assert html_response(conn |> Fixtures.log_in(user) |> post(~p"/w/#{new}"), 404)
      refute html_response(get(conn, ~p"/w/#{new}"), 404) =~ "Feuille de route"
    end
  end

  describe "signed out" do
    test "keeps the link in the session and goes to sign in", %{conn: conn, token: token} do
      conn = get(conn, ~p"/w/#{token}")

      assert redirected_to(conn) == ~p"/sign-in"
      assert get_session(conn, :return_to) == ~p"/w/#{token}"
      # never in the address
      refute redirected_to(conn) =~ token
      assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
    end

    test "posting goes to sign in too, and joins nothing", %{conn: conn, token: token} do
      conn = post(conn, ~p"/w/#{token}")

      assert redirected_to(conn) == ~p"/sign-in"
      assert get_session(conn, :return_to) == ~p"/w/#{token}"
      assert receptions() == 0
    end

    test "the sign-in page says why, without the document's title", %{conn: conn, token: token} do
      conn = get(conn, ~p"/w/#{token}")
      html = conn |> recycle() |> get(~p"/sign-in") |> html_response(200)

      assert html =~ ~s(id="link-notice")
      refute html =~ "Feuille de route"

      html = conn |> recycle() |> get(~p"/register") |> html_response(200)
      assert html =~ ~s(id="link-notice")
    end

    test "signing in with a password comes back to the link", %{conn: conn, token: token} do
      user = Fixtures.confirmed_user()
      conn = get(conn, ~p"/w/#{token}")

      conn =
        conn
        |> recycle()
        |> post(~p"/sign-in", %{
          "user" => %{"email" => user.email, "password" => Fixtures.password()}
        })

      assert redirected_to(conn) == ~p"/w/#{token}"
      assert get_session(conn, :return_to) == nil
      assert receptions() == 0
    end

    test "registering comes back to the link, then joins it", %{
      conn: conn,
      document: document,
      token: token
    } do
      conn = get(conn, ~p"/w/#{token}")

      conn =
        conn
        |> recycle()
        |> post(~p"/register", %{
          "user" => %{
            "email" => "joiner@example.com",
            "password" => Fixtures.password(),
            "password_confirmation" => Fixtures.password()
          }
        })

      assert redirected_to(conn) == ~p"/w/#{token}"
      user = signed_in_user(conn)

      # an account not confirmed yet may join
      assert html_response(conn |> recycle() |> get(~p"/w/#{token}"), 200) =~ "join-link"
      conn = conn |> recycle() |> post(~p"/w/#{token}")
      assert redirected_to(conn) == ~p"/documents/#{document.id}"
      assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)
    end

    test "a sign-in link used in the same browser comes back to the link", %{
      conn: conn,
      token: token
    } do
      user = Fixtures.confirmed_user()
      conn = get(conn, ~p"/w/#{token}")

      conn = conn |> recycle() |> post(~p"/magic-link", %{"user" => %{"email" => user.email}})
      conn = conn |> recycle() |> post(~p"/magic_link/#{link_token("/magic_link")}")

      assert redirected_to(conn) == ~p"/w/#{token}"
    end
  end

  describe "signed in" do
    test "GET asks to join, and changes nothing", %{conn: conn, token: token} do
      user = Fixtures.confirmed_user()
      conn = conn |> Fixtures.log_in(user) |> get(~p"/w/#{token}")

      html = html_response(conn, 200)
      document = LazyHTML.from_document(html)
      count = &(document |> LazyHTML.query(&1) |> Enum.count())

      assert document |> LazyHTML.query("#join-link #join-link-title") |> LazyHTML.text() =~
               "Feuille de route"

      assert count.(~s(#join-link-form[action="/w/#{token}"][method="post"])) == 1
      assert count.(~s(#join-link-form input[name="_csrf_token"])) == 1
      assert count.("#join-link-submit") == 1
      assert count.(~s(#join-link-cancel[href="/documents"])) == 1
      assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
      assert receptions() == 0
    end

    test "a viewer member is asked to join too", %{
      conn: conn,
      owner: owner,
      document: document,
      token: token
    } do
      viewer = Fixtures.confirmed_user()
      Fixtures.share!(owner, document, viewer, :viewer)

      assert html_response(conn |> Fixtures.log_in(viewer) |> get(~p"/w/#{token}"), 200) =~
               "join-link"
    end

    test "POST joins as an editor", %{conn: conn, document: document, token: token} do
      user = Fixtures.confirmed_user()
      conn = conn |> Fixtures.log_in(user) |> post(~p"/w/#{token}")

      assert redirected_to(conn) == ~p"/documents/#{document.id}"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Partagés avec moi"
      assert {:ok, %{role: :editor}} = Document.get_document(user, document.id)
      assert receptions() == 1
    end

    test "POST is protected against CSRF", %{token: token} do
      user = Fixtures.confirmed_user()

      conn =
        build_conn()
        |> Fixtures.log_in(user)
        |> put_private(:plug_skip_csrf_protection, false)

      assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
        post(conn, ~p"/w/#{token}", %{"_csrf_token" => "forged"})
      end

      assert receptions() == 0
    end

    test "the owner goes to the document", %{
      conn: conn,
      owner: owner,
      document: document,
      token: token
    } do
      for method <- [:get, :post] do
        conn = conn |> Fixtures.log_in(owner) |> dispatch(@endpoint, method, ~p"/w/#{token}")

        assert redirected_to(conn) == ~p"/documents/#{document.id}"
        assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "propriétaire"
      end

      assert receptions() == 0
    end

    test "an editor already goes to the document", %{
      conn: conn,
      owner: owner,
      document: document,
      token: token
    } do
      editor = Fixtures.confirmed_user()
      Fixtures.share!(owner, document, editor, :editor)

      conn = conn |> Fixtures.log_in(editor) |> get(~p"/w/#{token}")

      assert redirected_to(conn) == ~p"/documents/#{document.id}"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "déjà"
      assert receptions() == 0
    end
  end

  test "the tokens are not logged in parameters or HTTP request paths", %{
    conn: conn,
    owner: owner,
    document: document,
    token: token
  } do
    assert Phoenix.Logger.filter_values(%{"token" => "secret"}) == %{"token" => "[FILTERED]"}

    read_token = Fixtures.read_link!(owner, document)

    assert PadocsWeb.Endpoint.log_level(%Plug.Conn{path_info: ["w", token]}) == false
    assert PadocsWeb.Endpoint.log_level(%Plug.Conn{path_info: ["p", read_token]}) == false
    assert PadocsWeb.Endpoint.log_level(%Plug.Conn{path_info: ["documents"]}) == :info

    log =
      ExUnit.CaptureLog.capture_log([level: :info], fn ->
        _ = get(conn, ~p"/w/#{token}")
        _ = get(build_conn(), ~p"/p/#{read_token}")
      end)

    refute log =~ token
    refute log =~ read_token
  end
end
