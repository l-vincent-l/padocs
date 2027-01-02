defmodule PadocsWeb.PublicDocumentLiveTest do
  use PadocsWeb.ConnCase

  alias Padocs.Fixtures

  import Phoenix.LiveViewTest

  alias Padocs.Document

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    document = Fixtures.create_document!(owner, %{title: "Compte rendu"})
    token = Fixtures.read_link!(owner, document)
    %{owner: owner, document: document, token: token}
  end

  test "anyone reads the document, read-only, with the token", %{
    conn: conn,
    document: document,
    token: token
  } do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")

    assert has_element?(view, ".doc-stage #public-document.doc-sheet")
    assert has_element?(view, "#public-title", "Compte rendu")
    assert has_element?(view, "#public-badge")

    assert has_element?(
             view,
             ~s(#public-editor-#{document.id}[phx-hook="DocumentEditor"][data-editable="false"][data-public-token="#{token}"])
           )

    # nothing of the signed-in page, nor saving it, without an account
    refute has_element?(view, "#share-button")
    refute has_element?(view, "#documents")
    refute has_element?(view, "#public-save")
    refute has_element?(view, "#public-unsave")
  end

  test "an unknown token leads nowhere", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/p/unknown")

    assert has_element?(view, "#link-unavailable")
    assert has_element?(view, "#link-unavailable-sign-in")
    refute has_element?(view, "#public-document")
  end

  test "the token of a link to write reads nothing here", %{conn: conn, owner: owner} do
    document = Fixtures.create_document!(owner, %{title: "Brouillon"})
    token = Fixtures.write_link!(owner, document)

    {:ok, view, _html} = live(conn, ~p"/p/#{token}")

    assert has_element?(view, "#link-unavailable")
    refute has_element?(view, "#public-document")
  end

  test "a signed-in user who can read it goes to its page", %{
    conn: conn,
    owner: owner,
    document: document,
    token: token
  } do
    conn = Fixtures.log_in(conn, owner)
    path = ~p"/documents/#{document.id}"

    assert {:error, {:live_redirect, %{to: ^path}}} = live(conn, ~p"/p/#{token}")
  end

  test "a signed-in user without access reads it publicly", %{conn: conn, token: token} do
    conn = Fixtures.log_in(conn, register_user())
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")

    assert has_element?(view, "#public-document")
    refute has_element?(view, "#link-unavailable-sign-in")
    assert has_element?(view, "#public-save")
  end

  describe "saving the link among “Shared with me”" do
    setup %{conn: conn} do
      user = register_user()
      %{user: user, conn: Fixtures.log_in(conn, user)}
    end

    test "saves it without giving a role, then takes it out", %{
      conn: conn,
      user: user,
      document: document,
      token: token
    } do
      {:ok, view, _html} = live(conn, ~p"/p/#{token}")

      view |> element("#public-save") |> render_click()

      assert has_element?(view, "#public-unsave")
      refute has_element?(view, "#public-save")
      assert Document.saved_read_link?(user, token)
      assert [%{id: id, link_token: ^token}] = Document.list_shared_documents(user)
      assert id == document.id
      # still no role: neither its page, its history nor its tags
      assert {:error, :not_found} = Document.get_document(user, document.id)
      assert {:error, :forbidden} = Document.list_versions(user, document.id)
      assert Document.visible_tags(user) == []

      view |> element("#public-unsave") |> render_click()

      assert has_element?(view, "#public-save")
      refute Document.saved_read_link?(user, token)
      assert Document.list_shared_documents(user) == []
    end

    test "the page shows it saved when opened again", %{conn: conn, user: user, token: token} do
      {:ok, _document} = Document.save_read_link(user, token)

      {:ok, view, _html} = live(conn, ~p"/p/#{token}")

      assert has_element?(view, "#public-unsave")
    end

    test "a link renewed takes the saved link out", %{
      conn: conn,
      user: user,
      owner: owner,
      document: document,
      token: token
    } do
      {:ok, view, _html} = live(conn, ~p"/p/#{token}")
      view |> element("#public-save") |> render_click()

      _new = Fixtures.read_link!(owner, document)

      assert has_element?(view, "#link-unavailable")
      refute Document.saved_read_link?(user, token)
      assert Document.list_shared_documents(user) == []
    end

    test "late unsave_link or save_link after revocation is ignored without crashing", %{
      conn: conn,
      owner: owner,
      document: document,
      token: token
    } do
      {:ok, view, _html} = live(conn, ~p"/p/#{token}")
      view |> element("#public-save") |> render_click()

      :ok = Document.disable_link(owner, document.id, :viewer)
      assert has_element?(view, "#link-unavailable")

      render_hook(view, "unsave_link", %{})
      render_hook(view, "save_link", %{})
      assert has_element?(view, "#link-unavailable")
    end
  end

  test "a link removed or replaced while open closes the page", %{
    conn: conn,
    owner: owner,
    document: document,
    token: token
  } do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")
    :ok = Document.disable_link(owner, document.id, :viewer)
    assert has_element?(view, "#link-unavailable")

    token = Fixtures.read_link!(owner, document)
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")
    _new = Fixtures.read_link!(owner, document)
    assert has_element?(view, "#link-unavailable")
  end

  test "a link to write given does not disturb the readers", %{
    conn: conn,
    owner: owner,
    document: document,
    token: token
  } do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")

    _write = Fixtures.write_link!(owner, document)

    assert has_element?(view, "#public-document")
  end

  test "a document put in the trash closes the page", %{
    conn: conn,
    owner: owner,
    document: document,
    token: token
  } do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")
    :ok = Document.trash_document(owner, document.id)

    assert has_element?(view, "#link-unavailable")
  end

  test "a direct deletion broadcast on public_topic closes the page without reading the database",
       %{conn: conn, document: document, token: token} do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")

    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      Document.public_topic(document.id),
      {:document_deleted, document.id}
    )

    assert has_element?(view, "#link-unavailable")
  end

  test "a rename shows at once", %{conn: conn, owner: owner, document: document, token: token} do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")
    {:ok, _} = Document.rename_document(owner, document, "Nouveau titre")

    assert has_element?(view, "#public-title", "Nouveau titre")
  end

  test "the comments' authors are named without their address", %{
    conn: conn,
    owner: owner,
    token: token
  } do
    {:ok, view, _html} = live(conn, ~p"/p/#{token}")
    render_hook(view, "resolve_users", %{"ids" => [owner.id]})

    assert_reply(view, %{users: [%{id: id, username: "Membre"}]})
    assert id == owner.id
  end
end
