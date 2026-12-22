defmodule PadocsWeb.PreferencesLiveTest do
  use PadocsWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Padocs.{Accounts, Fixtures}

  setup %{conn: conn} do
    user = Fixtures.confirmed_user()
    %{conn: Fixtures.log_in(conn, user), user: user}
  end

  test "signed out, back to signing in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/preferences")
  end

  test "the language, the theme and the account", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/preferences")

    assert has_element?(view, "#language-form[action='/locale'][method=post]")
    assert has_element?(view, "#language-fr[aria-pressed=true]")
    assert has_element?(view, "#language-en[aria-pressed=false]")

    for theme <- ["system", "light", "dark"] do
      assert has_element?(view, "#theme-#{theme}[data-phx-theme=#{theme}]")
    end

    assert has_element?(view, "#preferences-palette")
    assert has_element?(view, "#preferences-layout")

    for palette <- ["braun", "prune"] do
      assert has_element?(
               view,
               ~s(#palette-#{palette}[data-phx-palette=#{palette}][phx-click*="phx:set-palette"])
             )
    end

    assert has_element?(view, "#palette-braun", "Atelier Braun")
    assert has_element?(view, "#palette-prune", "Atelier Prune")

    for layout <- ["sheet", "full"] do
      assert has_element?(
               view,
               ~s(#layout-#{layout}[data-phx-layout=#{layout}][phx-click*="phx:set-layout"])
             )
    end

    assert has_element?(view, "#layout-sheet", "Feuille encadrée")
    assert has_element?(view, "#layout-full", "Plein cadre")

    assert has_element?(view, "#account-email", user.email)
    assert has_element?(view, "#sign-out[data-method=delete][href='/sign-out']")
  end

  test "the language chosen is marked, and kept on the account", %{conn: conn, user: user} do
    conn =
      conn
      |> put_req_header("referer", "http://www.example.com/preferences")
      |> post(~p"/locale", %{"locale" => "en"})

    assert redirected_to(conn) == ~p"/preferences"
    assert Padocs.SqliteRepo.get!(Accounts.User, user.id).locale == "en"

    {:ok, view, _html} = conn |> recycle() |> live(~p"/preferences")
    assert has_element?(view, "#language-en[aria-pressed=true]")
    assert has_element?(view, "h1", "Preferences")
    assert has_element?(view, "#layout-sheet", "Framed sheet")
    assert has_element?(view, "#layout-full", "Full width")
  end

  test "the sidebar of a document leads there", %{conn: conn, user: user} do
    document = Fixtures.create_document!(user, %{title: "Notes"})
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

    assert has_element?(view, "#account #preferences-link[href='/preferences']", user.email)
  end

  test "a confirmed account has no confirmation button", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/preferences")

    refute has_element?(view, "#account-unconfirmed")
  end

  test "an unconfirmed account sends the confirmation link again" do
    user = Fixtures.register_user()
    to = [{"", user.email}]
    assert_received {:email, %Swoosh.Email{to: ^to}}

    {:ok, view, _html} = live(Fixtures.log_in(build_conn(), user), ~p"/preferences")
    assert has_element?(view, "#account-unconfirmed")

    view |> element("#resend-confirmation") |> render_click()

    assert_received {:email, %Swoosh.Email{to: ^to}}
    assert has_element?(view, "#resend-confirmation[disabled]")
  end
end
