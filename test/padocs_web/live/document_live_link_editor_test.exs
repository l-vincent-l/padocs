defmodule PadocsWeb.DocumentLiveLinkEditorTest do
  @moduledoc "The document's page for an editor through a link to write (see ADR 0014)."
  use PadocsWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Padocs.{Document, Fixtures}

  setup %{conn: conn} do
    owner = Fixtures.confirmed_user()
    user = Fixtures.confirmed_user()
    document = Fixtures.create_document!(owner, %{title: "Carnet"})
    {:ok, child} = Document.create_sub_document(owner, document.id)
    {:ok, child} = Document.rename_document(owner, child, "Page")
    token = Fixtures.write_link!(owner, document)
    Fixtures.join_write_link!(user, token)

    %{
      conn: Fixtures.log_in(conn, user),
      owner: owner,
      user: user,
      document: document,
      child: child,
      token: token
    }
  end

  test "edits the document and its sub-documents, without sharing them", %{
    conn: conn,
    document: document,
    child: child
  } do
    for doc <- [document, child] do
      {:ok, view, _html} = live(conn, ~p"/documents/#{doc.id}")

      assert has_element?(view, "#document-editor-#{doc.id}[data-editable='true']")
      refute has_element?(view, "#share-button")
      refute has_element?(view, "#trash-button")
      assert has_element?(view, "#leave-link-access")
    end
  end

  test "leaving names the document the link was given on", %{conn: conn, child: child} do
    {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")

    assert has_element?(view, "#leave-link-access[data-confirm*='Carnet']")
  end

  test "leaving goes back to the list with an info flash (not overwritten by error flash)", %{
    conn: conn,
    user: user,
    child: child,
    document: document
  } do
    {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")

    {:ok, next_view, _html} =
      view
      |> element("#leave-link-access")
      |> render_click()
      |> follow_redirect(conn, ~p"/documents")

    assert has_element?(next_view, "#flash-info", "Carnet")
    refute has_element?(next_view, "#flash-error")
    assert {:error, :not_found} = Document.get_document(user, document.id)
    assert {:error, :not_found} = Document.get_document(user, child.id)
  end

  test "leaving keeps a role given otherwise", %{
    conn: conn,
    owner: owner,
    user: user,
    document: document
  } do
    Fixtures.share!(owner, document, user, :viewer)
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
    path = ~p"/documents/#{document.id}"

    assert {:error, {:live_redirect, %{to: ^path}}} =
             view |> element("#leave-link-access") |> render_click()

    assert {:ok, %{role: :viewer}} = Document.get_document(user, document.id)
  end

  test "no way to leave without a link", %{owner: owner, document: document} do
    member = Fixtures.confirmed_user()
    Fixtures.share!(owner, document, member, :editor)

    {:ok, view, _html} =
      live(build_conn() |> Fixtures.log_in(member), ~p"/documents/#{document.id}")

    refute has_element?(view, "#leave-link-access")
  end

  test "a link renewed sends them back to the list", %{
    conn: conn,
    owner: owner,
    document: document,
    child: child
  } do
    {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")

    _new = Fixtures.write_link!(owner, document)

    assert_redirect(view, ~p"/documents")
  end

  test "a link removed sends them back to the list", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

    :ok = Document.disable_link(owner, document.id, :editor)

    {path, flash} = assert_redirect(view)
    assert path == ~p"/documents"
    assert flash["error"] =~ "retiré"
  end

  test "a viewer member is opened again read only when the link goes", %{
    conn: conn,
    owner: owner,
    user: user,
    document: document
  } do
    Fixtures.share!(owner, document, user, :viewer)
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

    :ok = Document.disable_link(owner, document.id, :editor)

    assert_redirect(view, ~p"/documents/#{document.id}")
  end

  test "the owner's pages are not disturbed by a link accepted", %{
    owner: owner,
    document: document
  } do
    {:ok, view, _html} =
      live(build_conn() |> Fixtures.log_in(owner), ~p"/documents/#{document.id}")

    Fixtures.join_write_link!(Fixtures.confirmed_user(), Fixtures.write_link!(owner, document))

    assert has_element?(view, "#document-editor-#{document.id}")
  end

  test "the document is among “Shared with me”, through a link", %{
    conn: conn,
    document: document
  } do
    {:ok, view, _html} = live(conn, ~p"/documents?scope=shared")

    assert has_element?(view, "#card-write-link-#{document.id}")
    assert has_element?(view, "#leave-link-#{document.id}")
  end
end
