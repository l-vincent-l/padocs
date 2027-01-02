defmodule PadocsWeb.SearchModalSharedTest do
  @moduledoc "“Shared with me” on the list of the documents, with the links (see ADR 0014)."
  use PadocsWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Padocs.{Document, Fixtures}

  setup %{conn: conn} do
    owner = Fixtures.confirmed_user()
    user = Fixtures.confirmed_user()
    %{conn: Fixtures.log_in(conn, user), owner: owner, user: user}
  end

  test "a link to read saved opens by its link, read only, without its tags", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    document = Fixtures.create_document!(owner, %{title: "Lu par lien"})
    {:ok, _tag} = Document.add_tag(owner, document.id, "confidentiel")
    token = Fixtures.read_link!(owner, document)
    {:ok, _document} = Document.save_read_link(user, token)

    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#search-results a[href='/p/#{token}']", "Lu par lien")
    refute has_element?(view, "#search-results a[href='/documents/#{document.id}']")
    assert has_element?(view, "#card-read-link-#{document.id}[aria-label]")
    refute has_element?(view, "#card-read-only-#{document.id}")
    refute has_element?(view, "#card-tags-#{document.id}")
    assert has_element?(view, "#leave-link-#{document.id}")
  end

  test "a member's document has neither mark nor way to leave", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    document = Fixtures.create_document!(owner, %{title: "Membre"})
    Fixtures.share!(owner, document, user, :editor)

    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#search-results a[href='/documents/#{document.id}']")
    refute has_element?(view, "#card-read-link-#{document.id}")
    refute has_element?(view, "#card-write-link-#{document.id}")
    refute has_element?(view, "#card-read-only-#{document.id}")
    refute has_element?(view, "#leave-link-#{document.id}")
  end

  test "a viewer member's document shows a read-only mark on its card and in search results", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    document = Fixtures.create_document!(owner, %{title: "Rapport lecture"})
    Fixtures.share!(owner, document, user, :viewer)
    Padocs.Document.Search.index_documents([document.id])

    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#search-results a[href='/documents/#{document.id}']")
    assert has_element?(view, "#card-read-only-#{document.id}[aria-label='Lecture seule']")
    refute has_element?(view, "#card-read-link-#{document.id}")
    refute has_element?(view, "#leave-link-#{document.id}")

    view
    |> form("#search-modal-form", search: %{query: "Rapport lecture"})
    |> render_change()

    render_async(view)

    assert has_element?(view, "#card-read-only-#{document.id}[aria-label='Lecture seule']")
  end

  test "a sub-document reached through its parent's link is marked, not left from here", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    root = Fixtures.create_document!(owner, %{title: "Racine"})
    {:ok, child} = Document.create_sub_document(owner, root.id)
    {:ok, child} = Document.rename_document(owner, child, "Enfant")
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, root))

    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#card-write-link-#{root.id}")
    assert has_element?(view, "#card-write-link-#{child.id}")
    assert has_element?(view, "#leave-link-#{root.id}")
    refute has_element?(view, "#leave-link-#{child.id}")
  end

  test "leaving a link to read takes it out of the list", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    document = Fixtures.create_document!(owner, %{title: "Lu"})
    token = Fixtures.read_link!(owner, document)
    {:ok, _document} = Document.save_read_link(user, token)
    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#leave-link-#{document.id}[data-confirm*='enregistrer']")

    view |> element("#leave-link-#{document.id}") |> render_click()

    refute has_element?(view, "#leave-link-#{document.id}")
    refute Document.saved_read_link?(user, token)
  end

  test "removing a stale read-link card does not drop a write link accepted on an ancestor", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    root = Fixtures.create_document!(owner, %{title: "Racine"})
    {:ok, child} = Document.create_sub_document(owner, root.id)
    {:ok, child} = Document.rename_document(owner, child, "Enfant")

    read_token = Fixtures.read_link!(owner, child)
    {:ok, _} = Document.save_read_link(user, read_token)
    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")
    assert has_element?(view, "#card-read-link-#{child.id}")

    # In another tab, user accepts a write link on the root document
    write_token = Fixtures.write_link!(owner, root)
    Fixtures.join_write_link!(user, write_token)

    # Clicking remove on the stale read-link card removes only the saved read
    # bookmark and leaves the write link on root intact.
    view |> element("#leave-link-#{child.id}") |> render_click()

    refute Document.saved_read_link?(user, read_token)
    assert {:ok, %{role: :editor}} = Document.get_document(user, root.id)
    assert {:ok, %{role: :editor}} = Document.get_document(user, child.id)
    assert has_element?(view, "#card-write-link-#{root.id}")
    assert has_element?(view, "#card-write-link-#{child.id}")
  end

  test "leaving a link to write takes the access away", %{
    conn: conn,
    owner: owner,
    user: user
  } do
    document = Fixtures.create_document!(owner, %{title: "Écrit"})
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))
    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    view |> element("#leave-link-#{document.id}") |> render_click()

    refute has_element?(view, "#search-results a[href='/documents/#{document.id}']")
    assert {:error, :not_found} = Document.get_document(user, document.id)
  end

  test "no way to leave out of “Shared with me”", %{conn: conn, owner: owner, user: user} do
    document = Fixtures.create_document!(owner, %{title: "Écrit"})
    Fixtures.join_write_link!(user, Fixtures.write_link!(owner, document))
    Document.opened(user, document)

    {:ok, view, _html} = live(conn, ~p"/documents?scope=recent")

    assert has_element?(view, "#search-results a[href='/documents/#{document.id}']")
    refute has_element?(view, "#leave-link-#{document.id}")
  end
end
