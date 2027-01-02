defmodule PadocsWeb.DocumentsLiveTest do
  use PadocsWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Padocs.Document
  alias Padocs.Fixtures

  setup %{conn: conn} do
    user = Fixtures.confirmed_user()
    %{conn: Fixtures.log_in(conn, user), user: user}
  end

  test "lists the documents opened last, the last first, each leading to it",
       %{conn: conn, user: user} do
    first = Fixtures.create_document!(user, %{title: "First"})
    second = Fixtures.create_document!(user, %{title: "Second"})
    unopened = Fixtures.create_document!(user, %{title: "Never opened"})
    {:ok, _view, _html} = live(conn, ~p"/documents/#{first.id}")
    {:ok, _view, _html} = live(conn, ~p"/documents/#{second.id}")

    {:ok, view, _html} = live(conn, ~p"/documents")

    assert page_title(view) =~ "Documents"
    assert has_element?(view, "#documents-title")
    refute has_element?(view, "#search-panel[role=dialog]")
    refute has_element?(view, "#search-close")
    assert has_element?(view, "#search-results > li:nth-child(2)#results-#{second.id}")
    assert has_element?(view, "#search-results > li:nth-child(3)#results-#{first.id}")
    refute has_element?(view, "#results-#{unopened.id}")

    # a link to another LiveView: navigated, not patched
    assert has_element?(
             view,
             ~s(#results-#{second.id} a[href="/documents/#{second.id}"][data-phx-link="redirect"])
           )

    assert has_element?(
             view,
             ~s(#header-preferences-link[href="/preferences?return_to=%2Fdocuments"])
           )
  end

  test "the filters picked go in the address, which the preferences come back to",
       %{conn: conn, user: user} do
    document = Fixtures.create_document!(user, %{title: "Tarte"})
    {:ok, tag} = Document.add_tag(user, document.id, "Recettes")
    {:ok, view, _html} = live(conn, ~p"/documents")
    preferences = "#header-preferences-link[href='/preferences?return_to="

    view |> element("#search-scope-own") |> render_click()
    assert_patch(view, ~p"/documents?scope=own")
    assert has_element?(view, preferences <> "%2Fdocuments%3Fscope%3Down']")

    view |> element("#search-tag-#{tag.id}") |> render_click()
    assert_patch(view, ~p"/documents?scope=own&tag=#{tag.id}")

    view |> element("#search-clear-scope") |> render_click()
    assert_patch(view, ~p"/documents?tag=#{tag.id}")

    view |> element("#search-clear-tag") |> render_click()
    assert_patch(view, ~p"/documents")
    assert has_element?(view, preferences <> "%2Fdocuments']")

    # both read again on the way in
    {:ok, view, _html} = live(conn, ~p"/documents?scope=own&tag=#{tag.id}")
    assert has_element?(view, "#search-active-scope")
    assert has_element?(view, "#search-active-tag")
  end

  test "lists the user's documents, or those shared with them", %{conn: conn, user: user} do
    other = Fixtures.confirmed_user()
    own = Fixtures.create_document!(user, %{title: "Mine"})
    shared = Fixtures.create_document!(other, %{title: "Shared"})
    Fixtures.share!(other, shared, user, :viewer)

    {:ok, view, _html} = live(conn, ~p"/documents")

    view |> element("#search-scope-own") |> render_click()
    assert has_element?(view, "#search-active-scope")
    assert has_element?(view, "#results-#{own.id}")
    refute has_element?(view, "#results-#{shared.id}")

    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")
    assert has_element?(view, "#results-#{shared.id}")
    refute has_element?(view, "#results-#{own.id}")
  end

  test "lists the last 50 of the user's documents, then more on demand",
       %{conn: conn, user: user} do
    [oldest | _] = for _ <- 1..51, do: Fixtures.create_document!(user)

    {:ok, view, _html} = live(conn, ~p"/documents?scope=own")
    refute has_element?(view, "#results-#{oldest.id}")
    assert has_element?(view, "#search-results > li:nth-child(51)")

    view |> element("#search-more") |> render_click()
    assert has_element?(view, "#results-#{oldest.id}")
    refute has_element?(view, "#search-more")
  end

  test "lists the trash, where a document is restored", %{conn: conn, user: user} do
    trashed = Fixtures.create_document!(user, %{title: "Trashed"})
    :ok = Document.trash_document(user, trashed.id)

    {:ok, view, _html} = live(conn, ~p"/documents?search=trash")
    refute has_element?(view, "#search-results a[href='/documents/#{trashed.id}']")

    view |> element("#restore-#{trashed.id}") |> render_click()
    refute has_element?(view, "#restore-#{trashed.id}")
    assert has_element?(view, "#flash-info", "restauré")
    assert Document.list_trash(user) == []
  end

  test "the mark of the bar is all there is to show here", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/documents")

    assert has_element?(view, ~s(#documents-link[aria-current="page"][href="/documents"]))
    refute has_element?(view, "#documents-link", "Documents")
  end

  test "the mark leads back here, saying so, from the other pages", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/preferences")

    assert has_element?(view, "#documents-link[href='/documents']", "Documents")
    refute has_element?(view, ~s(#documents-link[aria-current="page"]))
  end

  test "a tag of the address filters the list, if the user can see it",
       %{conn: conn, user: user} do
    tagged = Fixtures.create_document!(user, %{title: "Tagué"})
    untagged = Fixtures.create_document!(user, %{title: "Sans tag"})
    {:ok, tag} = Document.add_tag(user, tagged.id, "Recettes")

    {:ok, view, _html} = live(conn, ~p"/documents?tag=#{tag.id}")
    assert has_element?(view, "#search-active-tag", "Recettes")
    assert has_element?(view, "#results-#{tagged.id}")
    refute has_element?(view, "#results-#{untagged.id}")

    other = Fixtures.confirmed_user()
    hidden = Fixtures.create_document!(other, %{title: "Caché"})
    {:ok, hidden_tag} = Document.add_tag(other, hidden.id, "Secret")
    {:ok, view, _html} = live(conn, ~p"/documents?tag=#{hidden_tag.id}")
    refute has_element?(view, "#search-active-tag")
  end

  test "creates a document, opened at once", %{conn: conn, user: user} do
    {:ok, view, _html} = live(conn, ~p"/documents")

    assert {:error, {:live_redirect, %{to: "/documents/" <> id}}} =
             view |> element("#documents-new") |> render_click()

    assert %{owner_id: owner_id, title: nil} = Document.get_document!(id)
    assert owner_id == user.id
  end

  test "without any document, says so", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/documents")

    assert has_element?(view, "#search-results-empty")
    assert has_element?(view, "#documents-new")
  end

  test "header stays minimal without an administration link even for an administrator", %{
    conn: conn,
    user: user
  } do
    Fixtures.put_admin_emails(user.email)
    {:ok, view, _html} = live(conn, ~p"/documents")

    refute has_element?(view, "#header-admin-link")
    assert has_element?(view, "#header-preferences-link")
  end
end
