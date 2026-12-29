defmodule PadocsWeb.DocumentLiveTest do
  use PadocsWeb.ConnCase

  alias Padocs.Fixtures

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Padocs.Document

  defp register_user, do: Fixtures.confirmed_user()

  defp log_in(conn, user), do: Fixtures.log_in(conn, user)

  describe "signed in" do
    setup %{conn: conn} do
      user = register_user()
      %{conn: log_in(conn, user), user: user}
    end

    test "renaming updates the document and the sidebar", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      editor = "#document-editor-#{document.id}[phx-hook='DocumentEditor']"
      assert has_element?(view, "#{editor}[data-document-id='#{document.id}']")
      assert has_element?(view, "#documents-link[href='/documents']")
      assert has_element?(view, "#search-button")
      assert has_element?(view, "#search-button-collapsed")
      assert has_element?(view, "#{editor} [data-skeleton]")
      assert has_element?(view, "#{editor} [data-editor][hidden]")

      view |> element("#title-form") |> render_change(%{"title" => "Mon document"})

      assert Document.get_document!(document.id).title == "Mon document"
      assert has_element?(view, "#documents-#{document.id}", "Mon document")
    end

    test "the top bar keeps a search button when the menu is folded", %{
      conn: conn,
      user: user
    } do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#search-button-collapsed") |> render_click()
      assert has_element?(view, "#search-panel[role=dialog]")
    end

    test "shows content updates of the open document", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      new_time = DateTime.add(document.updated_at, 60, :second)

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Padocs.Document.YPersistence.topic(document.id),
        {:document_updated, document.id, new_time, nil}
      )

      assert has_element?(view, "#last-update", Calendar.strftime(new_time, "%d/%m/%Y %H:%M:%S"))
    end

    test "shows the title given by a save to an untitled document",
         %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Padocs.Document.YPersistence.topic(document.id),
        {:document_updated, document.id, DateTime.utc_now(), "Note du 01-02-2030"}
      )

      assert has_element?(view, "#document-title", "Note du 01-02-2030")
      assert has_element?(view, "#documents-#{document.id}", "Note du 01-02-2030")
      assert page_title(view) =~ "Note du 01-02-2030"
    end

    test "a save does not replace the title being typed", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#title-form") |> render_change(%{"title" => "Mon titre"})

      # saved before the title was typed
      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Padocs.Document.YPersistence.topic(document.id),
        {:document_updated, document.id, DateTime.utc_now(), "Note du 01-02-2030"}
      )

      assert has_element?(view, "#document-title", "Mon titre")
    end

    test "a title stays on one line: line breaks become spaces", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view
      |> element("#title-form")
      |> render_submit(%{"title" => "Compte rendu \r\n de l’assemblée\ngénérale"})

      assert Padocs.SqliteRepo.get!(Document.Document, document.id).title ==
               "Compte rendu de l’assemblée générale"
    end

    test "keeps the rename timestamp even when the re-read document has an older updated_at",
         %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{title: "Titre en base"})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      new_time = DateTime.add(document.updated_at, 60, :second)

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Padocs.Document.YPersistence.topic(document.id),
        {:document_renamed, document.id, "Titre obsolète", new_time}
      )

      assert has_element?(view, "#document-title", "Titre en base")
      assert has_element?(view, "#last-update", Calendar.strftime(new_time, "%d/%m/%Y %H:%M:%S"))
    end

    test "lists the people viewing the document", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      other = register_user()
      Fixtures.share!(user, document, other, :viewer)

      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      {:ok, other_view, _html} = live(log_in(build_conn(), other), ~p"/documents/#{document.id}")

      assert has_element?(view, "#viewers-#{user.id}")
      assert has_element?(view, "#viewers-#{other.id}")

      # the leave is handled asynchronously by the Presence tracker
      PadocsWeb.Presence.subscribe("viewers:#{document.id}")
      other_id = other.id
      GenServer.stop(other_view.pid)
      assert_receive {PadocsWeb.Presence, {:leave, %{id: ^other_id}}}

      refute has_element?(view, "#viewers-#{other.id}")
    end

    test "the open document being deleted redirects to the list", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Document.user_topic(user.id),
        {:document_deleted, document.id}
      )

      assert_redirect(view, ~p"/documents")
    end

    test "a deleted empty document leaves the sidebar", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{title: "Notes"})
      {:ok, other} = Document.create_sub_document(user, document.id)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      assert has_element?(view, "#documents-#{other.id}")

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Document.user_topic(user.id),
        {:document_deleted, other.id}
      )

      refute has_element?(view, "#documents-#{other.id}")
    end

    test "creating a document from the sidebar opens it", %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{title: "Notes"})
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#new-document") |> render_click()
      assert "/documents/" <> id = assert_patch(view)

      assert has_element?(view, "#document-editor-#{id}")
      assert has_element?(view, "#documents-#{id} > div.menu-active")
    end

    test "switching documents moves the editor, the active item and the viewer",
         %{conn: conn, user: user} do
      first = Fixtures.create_document!(user, %{title: "First"})
      second = Fixtures.create_document!(user, %{title: "Second"})
      {:ok, view, _html} = live(conn, ~p"/documents/#{first.id}")
      assert [_] = PadocsWeb.Presence.list_users("viewers:#{first.id}")

      render_patch(view, ~p"/documents/#{second.id}")

      assert has_element?(view, "#document-editor-#{second.id}")
      refute has_element?(view, "#document-editor-#{first.id}")
      assert has_element?(view, "#documents-#{second.id} > div.menu-active")
      refute has_element?(view, "#documents-#{first.id}")
      assert has_element?(view, "#viewers-#{user.id}")
      assert PadocsWeb.Presence.list_users("viewers:#{first.id}") == []
    end

    test "an unknown document redirects to the list", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/documents"}}} =
               live(conn, ~p"/documents/#{Ecto.UUID.generate()}")
    end

    test "another user's document redirects to the list", %{conn: conn} do
      document = Fixtures.create_document!(register_user(), %{title: "Notes"})

      assert {:error, {:live_redirect, %{to: "/documents"}}} =
               live(conn, ~p"/documents/#{document.id}")
    end

    test "an editor renames the document", %{conn: conn, user: user} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      Fixtures.share!(owner, document, user, :editor)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      assert has_element?(view, "#document-editor-#{document.id}[data-editable='true']")
      view |> element("#title-form") |> render_change(%{"title" => "Mon document"})

      assert Document.get_document!(document.id).title == "Mon document"
    end

    test "a rename shows on the other pages of the document", %{conn: conn, user: user} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      Fixtures.share!(owner, document, user, :viewer)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      {:ok, owner_view, _html} = live(log_in(build_conn(), owner), ~p"/documents/#{document.id}")

      owner_view |> element("#title-form") |> render_change(%{"title" => "Mon document"})

      assert has_element?(view, "#document-title", "Mon document")
      assert has_element?(view, "#documents-#{document.id}", "Mon document")
      assert page_title(view) =~ "Mon document"
    end

    test "a viewer reads the document without editing it", %{conn: conn, user: user} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      Fixtures.share!(owner, document, user, :viewer)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      assert has_element?(view, "#document-title[readonly]")
      assert has_element?(view, "#document-editor-#{document.id}[data-editable='false']")

      view |> element("#title-form") |> render_change(%{"title" => "Mon document"})
      assert Document.get_document!(document.id).title == "Notes"
    end
  end

  describe "sharing" do
    setup %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      %{conn: log_in(conn, owner), owner: owner, document: document}
    end

    test "the owner invites an address as editor", %{conn: conn, document: document} do
      editor = register_user()
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      refute has_element?(view, "#share-panel")
      view |> element("#share-button") |> render_click()
      assert has_element?(view, "#members-empty")

      view
      |> form("#share-form", share: %{email: editor.email, role: "editor"})
      |> render_submit()

      assert has_element?(view, "#members li", to_string(editor.email))
      assert has_element?(view, "#members li", "Éditeur")

      assert {:ok, %{role: :editor}} = Document.get_document(editor, document.id)
    end

    test "editor role select uses important primary classes while viewer keeps neutral styling",
         %{conn: conn, owner: owner, document: document} do
      editor = register_user()
      viewer = register_user()
      editor_membership = Fixtures.share!(owner, document, editor, :editor)
      viewer_membership = Fixtures.share!(owner, document, viewer, :viewer)

      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#share-button") |> render_click()

      assert has_element?(
               view,
               ~s(#role-#{editor_membership.id} select[class*="bg-primary!"][class*="border-primary!"][class*="text-primary-content"])
             )

      assert has_element?(
               view,
               ~s(#role-#{viewer_membership.id} select[class*="bg-base-100"][class*="text-base-content"])
             )

      refute has_element?(
               view,
               ~s(#role-#{viewer_membership.id} select[class*="bg-primary!"])
             )
    end

    test "the owner creates, replaces and removes a public link", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#share-button") |> render_click()

      refute has_element?(view, "#public-link-url")
      view |> element("#public-link-enable") |> render_click()

      {:ok, token} = Document.public_link_token(owner, document.id)
      assert has_element?(view, "#public-link-url[value$='/p/#{token}']")
      assert has_element?(view, "#public-link-copy[phx-hook]")

      view |> element("#public-link-regenerate") |> render_click()
      {:ok, new_token} = Document.public_link_token(owner, document.id)
      assert new_token != token
      assert has_element?(view, "#public-link-url[value$='/p/#{new_token}']")

      view |> element("#public-link-disable") |> render_click()
      assert {:ok, nil} = Document.public_link_token(owner, document.id)
      refute has_element?(view, "#public-link-url")
      assert has_element?(view, "#public-link-enable")
    end

    test "the share panel shows a link made on another page", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#share-button") |> render_click()

      {:ok, token} = Document.enable_public_link(owner, document.id)
      assert has_element?(view, "#public-link-url[value$='/p/#{token}']")
    end

    test "an address without account is refused", %{conn: conn, document: document} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#share-button") |> render_click()

      html =
        view
        |> form("#share-form", share: %{email: "nobody@example.com", role: "viewer"})
        |> render_submit()

      assert html =~ "aucun compte avec cette adresse"
      assert has_element?(view, "#members-empty")
    end

    test "the owner removes a member", %{conn: conn, owner: owner, document: document} do
      viewer = register_user()
      membership = Fixtures.share!(owner, document, viewer, :viewer)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#share-button") |> render_click()
      assert has_element?(view, "#members-#{membership.id}", "Lecteur")

      view |> element("#remove-#{membership.id}") |> render_click()

      refute has_element?(view, "#members-#{membership.id}")
      assert {:error, _} = Document.get_document(viewer, document.id)
    end

    test "the search modal finds documents by their text", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      other = Fixtures.create_document!(owner, %{title: "Recette de la tarte"})
      :ok = Document.SearchIndex.sync()
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#search-button") |> render_click()
      assert has_element?(view, "#search-panel[role=dialog]")

      view |> form("#search-modal-form", search: %{query: "tarte"}) |> render_change()
      # The search runs in the background
      assert render_async(view, 2_000) =~ "Recette de la tarte"
      assert has_element?(view, "#search-results a[href='/documents/#{other.id}']")

      view |> element("#search-close") |> render_click()
      refute has_element?(view, "#search-panel")
    end

    test "selecting the currently open document in search closes the modal", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      {:ok, _} = Document.rename_document(owner, document, "Document courant")
      :ok = Document.SearchIndex.sync()
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#search-button") |> render_click()
      assert has_element?(view, "#search-panel[role=dialog]")

      view |> form("#search-modal-form", search: %{query: "courant"}) |> render_change()
      assert render_async(view, 2_000) =~ "Document courant"

      view
      |> element("#search-results a[href='/documents/#{document.id}']")
      |> render_click()

      assert_patch(view, ~p"/documents/#{document.id}")
      refute has_element?(view, "#search-panel")
    end

    test "the share modal closes with its button and Escape", %{conn: conn, document: document} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#share-button") |> render_click()
      assert has_element?(view, "#share-modal[class~=modal-open] #share-panel[role=dialog]")

      view |> element("#share-close") |> render_click()
      refute has_element?(view, "#share-modal")

      view |> element("#share-button") |> render_click()
      view |> element("#share-modal") |> render_keydown(%{"key" => "Escape"})
      refute has_element?(view, "#share-modal")
    end

    test "the owner switches a member between viewer and editor",
         %{conn: conn, owner: owner, document: document} do
      member = register_user()
      membership = Fixtures.share!(owner, document, member, :viewer)
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")

      view |> element("#share-button") |> render_click()

      view
      |> form("#role-#{membership.id}", member: %{role: "editor"})
      |> render_change()

      assert has_element?(view, "#role-#{membership.id} option[selected][value=editor]")
      assert {:ok, %{role: :editor}} = Document.get_document(member, document.id)

      view
      |> form("#role-#{membership.id}", member: %{role: "viewer"})
      |> render_change()

      assert has_element?(view, "#role-#{membership.id} option[selected][value=viewer]")
      assert {:ok, %{role: :viewer}} = Document.get_document(member, document.id)
    end

    test "a member removed is sent back to the list", %{owner: owner, document: document} do
      viewer = register_user()
      membership = Fixtures.share!(owner, document, viewer, :viewer)
      {:ok, view, _html} = live(log_in(build_conn(), viewer), ~p"/documents/#{document.id}")

      :ok = Document.remove_member(owner, membership.id)

      assert_redirect(view, ~p"/documents")
    end

    test "a member whose role changes gets the page again", %{owner: owner, document: document} do
      member = register_user()
      Fixtures.share!(owner, document, member, :viewer)
      {:ok, view, _html} = live(log_in(build_conn(), member), ~p"/documents/#{document.id}")

      Fixtures.share!(owner, document, member, :editor)

      assert_redirect(view, ~p"/documents/#{document.id}")
    end

    test "members do not see the share button", %{owner: owner, document: document} do
      editor = register_user()
      Fixtures.share!(owner, document, editor, :editor)
      {:ok, view, _html} = live(log_in(build_conn(), editor), ~p"/documents/#{document.id}")

      refute has_element?(view, "#share-button")
    end
  end

  describe "/documents" do
    setup %{conn: conn} do
      user = register_user()
      %{conn: log_in(conn, user), user: user}
    end

    defp opened_at_documents(conn) do
      assert {:error, {_redirect, %{to: "/documents/" <> id}}} = live(conn, ~p"/documents")
      id
    end

    test "opens the document opened last", %{conn: conn, user: user} do
      first = Fixtures.create_document!(user, %{title: "First"})
      _last_updated = Fixtures.create_document!(user, %{title: "Last updated"})
      {:ok, _view, _html} = live(conn, ~p"/documents/#{first.id}")

      assert opened_at_documents(conn) == first.id
    end

    test "without one, opens the document updated last", %{conn: conn, user: user} do
      older = Fixtures.create_document!(user, %{title: "Older"})
      _newer = Fixtures.create_document!(user, %{title: "Newer"})
      Document.History.append(older.id, Yex.encode_state_as_update!(Yex.Doc.new()), "edited")

      assert opened_at_documents(conn) == older.id
    end

    test "skips a document opened last that can no longer be read", %{conn: conn, user: user} do
      owner = register_user()
      shared = Fixtures.create_document!(owner, %{title: "Shared"})
      membership = Fixtures.share!(owner, shared, user, :viewer)
      own = Fixtures.create_document!(user, %{title: "Mine"})
      {:ok, view, _html} = live(conn, ~p"/documents/#{shared.id}")
      :ok = Document.remove_member(owner, membership.id)
      assert_redirect(view, ~p"/documents")

      assert opened_at_documents(conn) == own.id
    end

    test "without any document, creates one", %{conn: conn, user: user} do
      id = opened_at_documents(conn)

      assert %{owner_id: owner_id, title: nil} = Document.get_document!(id)
      assert owner_id == user.id
    end

    test "the sub-documents show the tree of the open document, from its highest parent",
         %{conn: conn, user: user} do
      other = register_user()
      own = Fixtures.create_document!(user, %{title: "Mine"})
      {:ok, child} = Document.create_sub_document(user, own.id)
      {:ok, grandchild} = Document.create_sub_document(user, child.id)
      sibling = Fixtures.create_document!(user, %{title: "Another"})
      shared = Fixtures.create_document!(other, %{title: "Shared"})
      Fixtures.share!(other, shared, user, :viewer)

      {:ok, view, _html} = live(conn, ~p"/documents/#{own.id}")

      assert has_element?(
               view,
               "#sidebar-tree #documents > #documents-#{own.id} > div.menu-active"
             )

      assert has_element?(view, "#documents-#{own.id} #documents-#{child.id}")
      refute has_element?(view, "#documents-#{grandchild.id}")
      refute has_element?(view, "#documents-#{sibling.id}")
      refute has_element?(view, "#documents-#{shared.id}")

      # a sub-document, opened, shows in the tree of its parents, unfolded
      render_patch(view, ~p"/documents/#{child.id}")
      assert has_element?(view, "#documents > #documents-#{own.id}")
      assert has_element?(view, "#documents-#{own.id} #documents-#{child.id} > div.menu-active")
      assert has_element?(view, "#documents-#{child.id} #documents-#{grandchild.id}")
      refute has_element?(view, "#documents-#{sibling.id}")
    end

    test "the sidebar lists the documents opened last, the last first",
         %{conn: conn, user: user} do
      first = Fixtures.create_document!(user, %{title: "First"})
      second = Fixtures.create_document!(user, %{title: "Second"})
      unopened = Fixtures.create_document!(user, %{title: "Never opened"})

      {:ok, view, _html} = live(conn, ~p"/documents/#{first.id}")
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))
      view |> element("#sidebar-scope-recent") |> render_click()
      assert has_element?(view, ~s(#sidebar-scope-recent[aria-current="true"]))
      assert has_element?(view, "#sidebar-documents > #sidebar-#{first.id} > a.menu-active")
      refute has_element?(view, "#sidebar-#{unopened.id}")

      render_patch(view, ~p"/documents/#{second.id}")
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))
      view |> element("#sidebar-scope-recent") |> render_click()
      assert has_element?(view, "#sidebar-documents > li:nth-child(2)#sidebar-#{second.id}")
      assert has_element?(view, "#sidebar-documents > li:nth-child(3)#sidebar-#{first.id}")
      refute has_element?(view, "#sidebar-#{first.id} > a.menu-active")
    end

    test "the sidebar lists the user's documents, or those shared with them",
         %{conn: conn, user: user} do
      other = register_user()
      own = Fixtures.create_document!(user, %{title: "Mine"})
      shared = Fixtures.create_document!(other, %{title: "Shared"})
      Fixtures.share!(other, shared, user, :viewer)

      {:ok, view, _html} = live(conn, ~p"/documents/#{own.id}")
      assert has_element?(view, ~s(#sidebar-drawer[phx-update="ignore"]))

      view |> element("#sidebar-scope-own") |> render_click()
      refute_push_event(view, "close_mobile_drawer", %{})
      assert has_element?(view, ~s(#sidebar-scope-own[aria-current="true"]))
      assert has_element?(view, "#sidebar-#{own.id}")
      refute has_element?(view, "#sidebar-#{shared.id}")

      view |> element("#sidebar-scope-shared") |> render_click()
      assert has_element?(view, "#sidebar-#{shared.id} a[href='/documents/#{shared.id}']")
      refute has_element?(view, "#sidebar-#{own.id}")
    end

    test "the sidebar lists the last 50 of the user's documents, then more on demand",
         %{conn: conn, user: user} do
      [oldest | _] = documents = for _ <- 1..51, do: Fixtures.create_document!(user)
      {:ok, view, _html} = live(conn, ~p"/documents/#{List.last(documents).id}")

      view |> element("#sidebar-scope-own") |> render_click()
      refute has_element?(view, "#sidebar-#{oldest.id}")
      assert has_element?(view, "#sidebar-documents > li:nth-child(51)")

      view |> element("#sidebar-more") |> render_click()
      assert has_element?(view, "#sidebar-#{oldest.id}")
      refute has_element?(view, "#sidebar-more")
    end

    test "the sidebar lists the trash, where a document is restored",
         %{conn: conn, user: user} do
      document = Fixtures.create_document!(user, %{title: "Open"})
      trashed = Fixtures.create_document!(user, %{title: "Trashed"})
      :ok = Document.trash_document(user, trashed.id)

      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      refute has_element?(view, "#sidebar-#{trashed.id}")

      view |> element("#sidebar-scope-trash") |> render_click()
      refute has_element?(view, "#sidebar-#{trashed.id} a")

      assert has_element?(
               view,
               "#sidebar-open-trash[href='/documents/#{document.id}?search=trash']"
             )

      view |> element("#sidebar-restore-#{trashed.id}") |> render_click()
      refute has_element?(view, "#sidebar-#{trashed.id}")
      assert Document.list_trash(user) == []

      view |> element("#sidebar-scope-own") |> render_click()
      assert has_element?(view, "#sidebar-#{trashed.id}")
    end
  end

  describe "sidebar" do
    test "can be folded and resized, by the Sidebar hook", %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner)
      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")

      assert has_element?(view, "#app-drawer[phx-hook]")
      assert has_element?(view, "#sidebar-toggle[data-sidebar-toggle]")
      assert has_element?(view, ~s(#app-drawer > #sidebar-resize[role="separator"]))
    end

    test "the tree can be shown in the sidebar from the rail and breadcrumb", %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner)
      {:ok, child} = Document.create_sub_document(owner, document.id)
      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")

      assert has_element?(view, "#sidebar-scope-tree[aria-current=true]")
      assert has_element?(view, "#sidebar-tree:not(.hidden) #documents-#{document.id}")
      assert has_element?(view, "#sidebar-list.hidden")

      view |> element("#sidebar-scope-recent") |> render_click()
      assert has_element?(view, "#sidebar-scope-tree[aria-current=false]")
      assert has_element?(view, "#sidebar-tree.hidden")

      render_patch(view, ~p"/documents/#{child.id}")
      assert has_element?(view, "#sidebar-scope-tree[aria-current=true]")

      assert has_element?(
               view,
               "#sidebar-tree:not(.hidden) #documents-#{child.id} > div.menu-active"
             )

      assert has_element?(view, "#breadcrumb[phx-hook] #breadcrumb-current")

      assert has_element?(
               view,
               "#sync-pill-box[phx-update=ignore] #sync-pill[data-sync-indicator]"
             )
    end

    test "railbar holds the + menu, scopes, toggle and mobile drawer close attributes", %{
      conn: conn
    } do
      owner = register_user()
      viewer = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      Fixtures.share!(owner, document, viewer, :viewer)

      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")

      assert has_element?(view, "#icon-rail #sidebar-toggle[data-sidebar-toggle] svg")
      assert has_element?(view, "#icon-rail #sidebar-scope-tree svg")
      assert has_element?(view, "#icon-rail #new-document-group[data-import]")

      assert has_element?(
               view,
               "#new-document-more[aria-expanded=false][aria-controls=new-document-menu]"
             )

      assert has_element?(view, "#new-document-menu[data-import-menu]")
      assert has_element?(view, "#new-document[data-drawer-close]")
      assert has_element?(view, "#new-sub-document[data-drawer-close]")
      assert has_element?(view, "#search-button[data-drawer-close]")
      assert has_element?(view, "#import-files")
      assert has_element?(view, "#import-folder-files")
      assert has_element?(view, "#documents-#{document.id}-new[data-drawer-close]")

      for scope <- ~w(tree recent own shared trash) do
        assert has_element?(view, "#sidebar-scope-#{scope}[data-rail-scope]")
        refute has_element?(view, "#sidebar-scope-#{scope}[data-drawer-close]")
      end

      # Unknown scope is ignored cleanly
      render_click(view, "pick_sidebar_scope", %{"scope" => "unknown"})
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))

      # Trash link carries data-drawer-close
      view |> element("#sidebar-scope-trash") |> render_click()
      assert has_element?(view, "#sidebar-open-trash[data-drawer-close]")

      # Viewer cannot create a sub-document from the + menu
      {:ok, viewer_view, _html} =
        live(log_in(build_conn(), viewer), ~p"/documents/#{document.id}")

      assert has_element?(viewer_view, "#new-document[data-drawer-close]")
      refute has_element?(viewer_view, "#new-sub-document")
    end

    test "breadcrumb menu switches the sidebar back to the tree and tree indicator reflects hierarchy",
         %{conn: conn} do
      owner = register_user()
      standalone = Fixtures.create_document!(owner, %{title: "Isolé"})
      parent = Fixtures.create_document!(owner, %{title: "Projet"})
      {:ok, _child} = Document.create_sub_document(owner, parent.id)

      # Standalone document has no tree indicator dot when another scope is active
      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{standalone.id}")
      view |> element("#sidebar-scope-recent") |> render_click()
      refute has_element?(view, "#sidebar-scope-tree span.rounded-full.bg-primary")

      # Document with children shows the tree dot when another scope is active,
      # and breadcrumb's "Show in sidebar" switches back to :tree
      {:ok, view, _html} = live(log_in(build_conn(), owner), ~p"/documents/#{parent.id}")
      view |> element("#sidebar-scope-own") |> render_click()
      assert has_element?(view, "#sidebar-scope-tree span.rounded-full.bg-primary")
      assert has_element?(view, "#breadcrumb-menu-#{parent.id}-tree[data-sidebar-open]")

      view |> element("#breadcrumb-menu-#{parent.id}-tree") |> render_click()
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))
      assert has_element?(view, "#sidebar-tree:not(.hidden) #documents-#{parent.id}")
      refute has_element?(view, "#sidebar-scope-tree span.rounded-full.bg-primary")
    end

    test "opening another document switches back to the tree and closes the mobile drawer, even when standalone",
         %{conn: conn} do
      owner = register_user()
      first = Fixtures.create_document!(owner, %{title: "Un"})
      second = Fixtures.create_document!(owner, %{title: "Deux"})

      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{first.id}")

      view |> element("#sidebar-scope-own") |> render_click()
      assert has_element?(view, ~s(#sidebar-scope-own[aria-current="true"]))

      render_patch(view, ~p"/documents/#{second.id}")
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))
      assert_push_event(view, "close_mobile_drawer", %{})

      # Creating a brand-new standalone document also returns to :tree and closes drawer
      view |> element("#sidebar-scope-recent") |> render_click()
      view |> element("#new-document") |> render_click()
      assert has_element?(view, ~s(#sidebar-scope-tree[aria-current="true"]))
      assert_push_event(view, "close_mobile_drawer", %{})

      # Closing ?search=trash on the same document keeps :trash selected
      view |> element("#sidebar-scope-trash") |> render_click()
      view |> element("#sidebar-open-trash") |> render_click()
      assert has_element?(view, "#search-panel")
      view |> element("#search-close") |> render_click()
      refute has_element?(view, "#search-panel")
      assert has_element?(view, ~s(#sidebar-scope-trash[aria-current="true"]))
    end

    test "header sync indicator stays visible on mobile, opens history, and updates last update live",
         %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")

      assert has_element?(
               view,
               ~s|div.inline-flex:not(.hidden) > #sync-pill-box[phx-update="ignore"]|
             )

      assert has_element?(view, ~s(#sync-pill[data-sync-indicator][data-state="syncing"]))
      assert has_element?(view, "#sync-pill", "Synchronisé")
      assert has_element?(view, "#sync-pill", "Synchronisation")
      assert has_element?(view, "#sync-pill", "Hors ligne")
      assert has_element?(view, "#sync-pill", "Serveur indisponible")
      assert has_element?(view, "#sync-tooltip #last-update")
      assert has_element?(view, "#sync-tooltip #sync-history-button")

      new_time = DateTime.add(document.updated_at, 60, :second)
      expected_time = Calendar.strftime(new_time, "%d/%m/%Y %H:%M:%S") <> " UTC"

      Phoenix.PubSub.broadcast(
        Padocs.PubSub,
        Padocs.Document.YPersistence.topic(document.id),
        {:document_updated, document.id, new_time, document.title}
      )

      assert has_element?(view, "#last-update", expected_time)

      view |> element("#sync-pill") |> render_click()
      assert has_element?(view, "#history-panel")

      view |> element("#history-close") |> render_click()
      refute has_element?(view, "#history-panel")

      view |> element("#sync-history-button") |> render_click()
      assert has_element?(view, "#history-panel")
    end
  end

  describe "sub-documents" do
    setup %{conn: conn} do
      owner = register_user()
      parent = Fixtures.create_document!(owner, %{title: "Projet"})
      %{conn: log_in(conn, owner), owner: owner, parent: parent}
    end

    test "an editor creates one from the sidebar, opened under its parent",
         %{conn: conn, parent: parent} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      view |> element("#documents-#{parent.id}-new") |> render_click()

      [child] =
        Padocs.SqliteRepo.all(from d in Document.Document, where: d.parent_id == ^parent.id)

      assert_patch(view, ~p"/documents/#{child.id}")

      assert has_element?(
               view,
               "#documents-#{parent.id} #documents-#{child.id} > div.menu-active"
             )

      assert has_element?(view, "#breadcrumb-#{parent.id}", "Projet")
    end

    test "the breadcrumb's menus list the sub-documents, and create one",
         %{conn: conn, owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, sibling} = Document.create_sub_document(owner, parent.id)
      {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")

      # no menu before the first document of the path
      assert has_element?(view, "#breadcrumb > #breadcrumb-#{parent.id}:first-child")
      menu = "#breadcrumb-menu-#{parent.id}[popover]"
      # the open document, with the › before it, opens the list of its level
      assert has_element?(
               view,
               ~s(#breadcrumb-current[aria-current="page"][popovertarget="breadcrumb-menu-#{parent.id}"])
             )

      assert has_element?(view, ~s(#{menu} a[aria-current="true"][href="/documents/#{child.id}"]))

      assert has_element?(
               view,
               ~s(#{menu} a[aria-current="false"][href="/documents/#{sibling.id}"])
             )

      assert has_element?(view, ~s(#{menu} [data-sidebar-open][phx-value-scope="tree"]))

      # the open document has no sub-document: "+" creates the first one
      refute has_element?(view, "#breadcrumb-sub-documents")
      view |> element("#breadcrumb-new") |> render_click()

      [grandchild] =
        Padocs.SqliteRepo.all(from d in Document.Document, where: d.parent_id == ^child.id)

      assert_patch(view, ~p"/documents/#{grandchild.id}")

      # back to it: the button says how many sub-documents it lists, lists
      # it, and creates another from its menu
      render_patch(view, ~p"/documents/#{child.id}")
      refute has_element?(view, "#breadcrumb-new")

      assert has_element?(
               view,
               ~s(#breadcrumb-sub-documents[popovertarget="breadcrumb-menu-#{child.id}"])
             )

      assert view |> element("#breadcrumb-sub-documents") |> render() =~ "1 sous-document"

      assert has_element?(
               view,
               "#breadcrumb-menu-#{child.id} a[href='/documents/#{grandchild.id}']"
             )

      view |> element("#breadcrumb-menu-#{child.id}-new") |> render_click()

      assert Padocs.SqliteRepo.aggregate(
               from(d in Document.Document, where: d.parent_id == ^child.id),
               :count
             ) == 2
    end

    test "a viewer is offered no sub-document to create from the breadcrumb", %{parent: parent} do
      viewer = register_user()
      owner = Padocs.SqliteRepo.get!(Padocs.Accounts.User, parent.owner_id)
      Fixtures.share!(owner, parent, viewer, :viewer)
      {:ok, view, _html} = live(log_in(build_conn(), viewer), ~p"/documents/#{parent.id}")

      refute has_element?(view, "#breadcrumb-new")
    end

    test "an empty document shows it will be deleted, then goes when left",
         %{conn: conn, owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")
      editor = "#document-editor-#{child.id}[data-report-empty]"

      # Not before its editor says it is empty
      refute has_element?(view, "#documents-#{child.id}-empty")

      view |> element(editor) |> render_hook("body_emptiness", %{id: child.id, empty: true})
      assert has_element?(view, "#documents-#{child.id}-empty[title]")

      view |> element(editor) |> render_hook("body_emptiness", %{id: child.id, empty: false})
      refute has_element?(view, "#documents-#{child.id}-empty")

      view |> element(editor) |> render_hook("body_emptiness", %{id: child.id, empty: true})

      view
      |> element("#documents-#{parent.id} a[href='/documents/#{parent.id}']")
      |> render_click()

      assert has_element?(view, "#documents-#{child.id}-deleting")
      refute has_element?(view, "#documents-#{child.id}-empty")

      # deleted by its DocServer, a few seconds later (see YPersistence)
      send(view.pid, {:document_deleted, child.id})
      refute has_element?(view, "#documents-#{child.id}")
    end

    test "a document with a title or sub-documents is not shown as deleted",
         %{conn: conn, owner: owner, parent: parent} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")
      editor = "#document-editor-#{parent.id}"

      # its body empty, but it has a title
      view |> element(editor) |> render_hook("body_emptiness", %{id: parent.id, empty: true})
      refute has_element?(view, "#documents-#{parent.id}-empty")

      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, _} = Document.rename_document(owner, parent, "")
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")
      view |> element(editor) |> render_hook("body_emptiness", %{id: parent.id, empty: true})

      # no title, but a sub-document: kept when left
      refute has_element?(view, "#documents-#{parent.id}-empty")
      render_patch(view, ~p"/documents/#{child.id}")
      refute has_element?(view, "#documents-#{parent.id}-deleting")
    end

    test "the sub-documents of a sub-document unfold on demand",
         %{conn: conn, owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      assert has_element?(view, "#documents-#{parent.id} #documents-#{child.id}")
      refute has_element?(view, "#documents-#{grandchild.id}")

      view |> element("#documents-#{child.id}-toggle") |> render_click()
      assert has_element?(view, "#documents-#{child.id} #documents-#{grandchild.id}")

      view |> element("#documents-#{child.id}-toggle") |> render_click()
      refute has_element?(view, "#documents-#{grandchild.id}")
    end

    test "a sub-document shows its parents in the breadcrumb",
         %{conn: conn, owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)

      {:ok, view, _html} = live(conn, ~p"/documents/#{grandchild.id}")

      assert has_element?(view, "#breadcrumb-#{parent.id}")
      assert has_element?(view, "#breadcrumb-#{child.id}")
      # and in the sidebar, the whole tree, unfolded down to it
      assert has_element?(view, "#documents > #documents-#{parent.id}")

      assert has_element?(
               view,
               "#documents-#{child.id} #documents-#{grandchild.id} > div.menu-active"
             )
    end

    test "the tree starts below a parent the user cannot read",
         %{owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      {:ok, grandchild} = Document.create_sub_document(owner, child.id)
      member = register_user()
      Fixtures.share!(owner, child, member, :editor)

      {:ok, view, _html} = live(log_in(build_conn(), member), ~p"/documents/#{grandchild.id}")

      assert has_element?(view, "#documents > #documents-#{child.id}")
      assert has_element?(view, "#documents-#{child.id} #documents-#{grandchild.id}")
      refute has_element?(view, "#documents-#{parent.id}")
    end

    test "a viewer sees the sub-documents, without creating any",
         %{owner: owner, parent: parent} do
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      viewer = register_user()
      Fixtures.share!(owner, parent, viewer, :viewer)

      {:ok, view, _html} = live(log_in(build_conn(), viewer), ~p"/documents/#{parent.id}")

      assert has_element?(view, "#documents-#{parent.id} #documents-#{child.id}")
      refute has_element?(view, "#documents-#{parent.id}-new")
      refute has_element?(view, ~s(#documents-#{child.id} > div[draggable="true"]))
      # the menu only exports
      assert has_element?(view, "#export-pdf")
      refute has_element?(view, "#share-button")
      refute has_element?(view, "#move-button")
      refute has_element?(view, "#trash-button")
    end
  end

  describe "inherited accesses" do
    setup %{conn: conn} do
      owner = register_user()
      parent = Fixtures.create_document!(owner, %{title: "Projet"})
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      %{conn: log_in(conn, owner), owner: owner, parent: parent, child: child}
    end

    test "the share panel lists those of the parents, apart from the members",
         %{conn: conn, owner: owner, parent: parent, child: child} do
      inherited = register_user()
      Fixtures.share!(owner, parent, inherited, :editor)
      direct = register_user()
      Fixtures.share!(owner, child, direct, :viewer)

      {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")
      view |> element("#share-button") |> render_click()

      assert has_element?(view, "#members", direct.email)
      refute has_element?(view, "#members", inherited.email)
      assert has_element?(view, "#inherited-#{inherited.id}", "Éditeur")
      assert has_element?(view, "#inherited-#{inherited.id}-from", "Projet")
      refute has_element?(view, "#inherited-#{direct.id}")

      view |> element("#inherited-#{inherited.id}-from") |> render_click()
      assert_patch(view, ~p"/documents/#{parent.id}")
    end

    test "a document without parent has none", %{conn: conn, parent: parent} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")
      view |> element("#share-button") |> render_click()

      refute has_element?(view, "#inherited-accesses")
    end
  end

  describe "moving documents" do
    setup %{conn: conn} do
      owner = register_user()
      parent = Fixtures.create_document!(owner, %{title: "Projet"})
      {:ok, child} = Document.create_sub_document(owner, parent.id)
      other = Fixtures.create_document!(owner, %{title: "Autre"})
      %{conn: log_in(conn, owner), owner: owner, parent: parent, child: child, other: other}
    end

    test "a sub-document dropped onto another goes under it, unfolded",
         %{conn: conn, owner: owner, parent: parent, child: child} do
      {:ok, sibling} = Document.create_sub_document(owner, parent.id)
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")
      assert has_element?(view, ~s(#documents-#{child.id} > div[draggable="true"]))

      view
      |> element("#documents-tree")
      |> render_hook("move_document", %{"id" => child.id, "parent_id" => sibling.id})

      assert has_element?(view, "#documents-#{sibling.id} #documents-#{child.id}")
      assert {:ok, %{parent_id: parent_id}} = Document.get_document(owner, child.id)
      assert parent_id == sibling.id
    end

    test "a document dropped onto the root leaves its parent",
         %{conn: conn, owner: owner, parent: parent, child: child} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      view
      |> element("#documents-tree")
      |> render_hook("move_document", %{"id" => child.id, "parent_id" => nil})

      # no longer a sub-document of the open document
      refute has_element?(view, "#documents-#{child.id}")
      assert {:ok, %{parent_id: nil}} = Document.get_document(owner, child.id)
    end

    test "a document cannot go under one of its descendants",
         %{conn: conn, parent: parent, child: child} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      view
      |> element("#documents-tree")
      |> render_hook("move_document", %{"id" => parent.id, "parent_id" => child.id})

      assert has_element?(view, "#documents > #documents-#{parent.id}")
      assert has_element?(view, "#flash-error")
    end

    test "the move panel moves the open document, the breadcrumb following",
         %{conn: conn, parent: parent, child: child, other: other} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")
      assert has_element?(view, "#breadcrumb-#{parent.id}")

      view |> element("#move-button") |> render_click()
      # neither its parent nor itself
      refute has_element?(view, "#move-to-#{parent.id}")
      refute has_element?(view, "#move-to-#{child.id}")
      assert has_element?(view, "#move-to-root")

      view |> element("#move-to-#{other.id}") |> render_click()

      refute has_element?(view, "#move-panel")
      assert has_element?(view, "#breadcrumb-#{other.id}")
      refute has_element?(view, "#breadcrumb-#{parent.id}")
      assert has_element?(view, "#documents > #documents-#{other.id}")
      assert has_element?(view, "#documents-#{other.id} #documents-#{child.id}")
    end

    test "the move panel moves the open document to the root",
         %{conn: conn, parent: parent, child: child} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{child.id}")

      view |> element("#move-button") |> render_click()
      view |> element("#move-to-root") |> render_click()

      refute has_element?(view, "#breadcrumb-#{parent.id}")
      refute has_element?(view, "#documents-#{parent.id} #documents-#{child.id}")
    end

    test "a move on another page shows in the sidebar",
         %{conn: conn, owner: owner, child: child, other: other} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{other.id}")

      {:ok, _} = Document.move_document(owner, child.id, other.id)

      # the open document is unfolded
      _ = render(view)
      assert has_element?(view, "#documents-#{other.id} #documents-#{child.id}")
    end
  end

  describe "tags" do
    setup %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Notes"})
      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")
      %{owner: owner, document: document, view: view}
    end

    defp add_tag(view, label) do
      view |> element("#add-tag") |> render_click()
      view |> form("#tag-form", %{"label" => label}) |> render_submit()
    end

    test "an editor adds a tag", %{document: document, view: view} do
      add_tag(view, "Urgent")

      assert [%{id: id, label: "Urgent"}] = Document.list_tags(document.id)
      assert has_element?(view, "#tags-#{id}", "Urgent")
      refute has_element?(view, "#tag-form")
    end

    test "the field suggests the tags of the user's other documents",
         %{owner: owner, document: document, view: view} do
      other = Fixtures.create_document!(owner, %{title: "Other"})
      {:ok, _} = Document.add_tag(owner, other.id, "Recettes")
      {:ok, _} = Document.add_tag(owner, document.id, "Urgent")

      view |> element("#add-tag") |> render_click()

      assert has_element?(view, "#tag-suggestions option[value='Recettes']")
      refute has_element?(view, "#tag-suggestions option[value='Urgent']")
    end

    test "an editor removes a tag", %{owner: owner, document: document, view: view} do
      {:ok, tag} = Document.add_tag(owner, document.id, "Urgent")
      assert has_element?(view, "#tags-#{tag.id}")

      view |> element("#tags-#{tag.id} button[phx-click=remove_tag]") |> render_click()

      assert Document.list_tags(document.id) == []
      refute has_element?(view, "#tags-#{tag.id}")
    end

    test "a tag opens the search on the documents carrying it",
         %{owner: owner, document: document, view: view} do
      other = Fixtures.create_document!(owner, %{title: "Autre"})
      untagged = Fixtures.create_document!(owner, %{title: "Sans tag"})
      {:ok, tag} = Document.add_tag(owner, document.id, "Recettes")
      {:ok, _} = Document.add_tag(owner, other.id, "Recettes")

      view |> element("#tags-#{tag.id} button[phx-click=search_tag]") |> render_click()

      assert has_element?(view, "#search-panel #search-active-tag", "Recettes")
      assert has_element?(view, "#search-results a[href='/documents/#{document.id}']")
      assert has_element?(view, "#search-results a[href='/documents/#{other.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{untagged.id}']")
    end

    test "a viewer sees the tags without changing them",
         %{conn: conn, owner: owner, document: document} do
      viewer = register_user()
      Fixtures.share!(owner, document, viewer, :viewer)
      {:ok, tag} = Document.add_tag(owner, document.id, "Urgent")
      {:ok, view, _html} = live(log_in(conn, viewer), ~p"/documents/#{document.id}")

      assert has_element?(view, "#tags-#{tag.id}", "Urgent")
      refute has_element?(view, "#tags-#{tag.id} button[phx-click=remove_tag]")
      refute has_element?(view, "#add-tag")
    end

    test "tags changed on another page show here", %{owner: owner, document: document} do
      {:ok, other_view, _html} = live(log_in(build_conn(), owner), ~p"/documents/#{document.id}")

      {:ok, tag} = Document.add_tag(owner, document.id, "Urgent")

      assert has_element?(other_view, "#tags-#{tag.id}", "Urgent")
    end
  end

  describe "import" do
    setup %{conn: conn} do
      user = register_user()
      document = Fixtures.create_document!(user, %{title: "Notes"})
      {:ok, view, _html} = live(log_in(conn, user), ~p"/documents/#{document.id}")
      %{user: user, view: view}
    end

    # The Yjs state the DocumentImport hook sends for a file holding `text`.
    defp import_state(text), do: text |> state() |> Base.encode64()

    test "the menu beside New document offers a file input and a folder input to the hook",
         %{view: view} do
      assert has_element?(view, "#new-document-more[aria-controls=new-document-menu]")

      assert has_element?(
               view,
               "#new-document-menu #import-document input#import-files[type=file][multiple][phx-hook=DocumentImport]"
             )

      assert has_element?(
               view,
               "#new-document-menu #import-folder input#import-folder-files[type=file][webkitdirectory][phx-hook=DocumentImport]"
             )
    end

    test "creates a document from a converted file", %{user: user, view: view} do
      render_hook(view, "import_document", %{
        "name" => "Recette des crêpes.md",
        "state" => import_state("Farine, œufs, lait")
      })

      assert_reply(view, %{id: id})

      document = Document.get_document!(id)
      assert document.owner_id == user.id
      assert document.title == "Recette des crêpes"
      assert Document.markdown(document) == "Farine, œufs, lait"
    end

    test "reports a file it could not import", %{view: view} do
      html = render_hook(view, "import_document", %{"name" => "x.md", "state" => "not base64!"})
      assert_reply(view, %{})
      assert html =~ "Impossible d&#39;importer « x.md »"

      html = render_hook(view, "import_failed", %{"name" => "big.md", "reason" => "too_large"})
      assert html =~ "trop volumineux (2 Mo au plus)"
    end

    test "tells the images on other sites copied, and those left as links", %{view: view} do
      html =
        render_hook(view, "import_document", %{
          "name" => "Notes.md",
          "state" => import_state("Notes"),
          "copied_images" => 12,
          "uncopied_images" => 2
        })

      assert html =~
               "« Notes » importé, 12 images externes copiées, 2 images externes injoignables, laissées en lien"
    end

    test "the file input takes Word files", %{view: view} do
      assert has_element?(view, "#import-files[accept*='.docx']")
    end

    test "tells the images of a Word file left out", %{view: view} do
      html =
        render_hook(view, "import_document", %{
          "name" => "Rapport.docx",
          "state" => import_state("Résumé"),
          "missing_images" => 3
        })

      assert_reply(view, %{id: _id})
      assert html =~ "« Rapport » importé, sans ses 3 images"

      html =
        render_hook(view, "import_failed", %{
          "name" => "big.docx",
          "reason" => "too_large",
          "max_bytes" => 10_000_000
        })

      assert html =~ "trop volumineux (10 Mo au plus)"
    end
  end

  describe "archive import" do
    setup %{conn: conn} do
      user = register_user()
      document = Fixtures.create_document!(user, %{title: "Notes"})
      {:ok, view, _html} = live(log_in(conn, user), ~p"/documents/#{document.id}")
      %{user: user, view: view}
    end

    test "the file input takes zip archives", %{view: view} do
      assert has_element?(view, "#import-files[accept*='.zip']")
    end

    test "plans the documents of an archive from its paths", %{view: view} do
      render_hook(view, "import_archive_plan", %{
        "name" => "Coffre.zip",
        "paths" => ["Coffre/A.md", "Coffre/img/x.png", "Coffre/b.xlsx"]
      })

      assert_reply(view, %{documents: documents, attachments: attachments, skipped: skipped})

      # each with its id, for the links between them
      assert [
               %{key: 0, title: "Coffre", parent: nil, id: root_id},
               %{key: 1, title: "A", path: "Coffre/A.md", parent: 0, id: id}
             ] = documents

      assert {:ok, _} = Ecto.UUID.cast(root_id)
      assert root_id != id
      assert attachments == ["Coffre/img/x.png"]
      assert skipped == [%{path: "Coffre/b.xlsx", reason: "unsupported"}]
    end

    # The plan of an archive of `paths`: the ids of its documents, by key.
    defp plan_archive(view, paths) do
      render_hook(view, "import_archive_plan", %{"name" => "Coffre.zip", "paths" => paths})
      assert_reply(view, %{documents: documents})
      Map.new(documents, &{&1.key, &1.id})
    end

    test "creates each document of the plan under its parent, with its id and its front matter",
         %{user: user, view: view} do
      ids = plan_archive(view, ["Coffre/recette-crepes.md"])

      # a folder: no content
      render_hook(view, "import_archive_document", %{"key" => 0, "title" => "Coffre"})
      assert_reply(view, %{id: root_id})
      assert root_id == ids[0]

      render_hook(view, "import_archive_document", %{
        "key" => 1,
        "title" => "recette-crepes",
        "state" => import_state("Farine, œufs, lait"),
        "front_matter" => "title: Crêpes\ntags: [dessert, rapide]"
      })

      assert_reply(view, %{id: id})
      assert id == ids[1]

      root = Document.get_document!(root_id)
      assert root.title == "Coffre"
      assert root.owner_id == user.id

      document = Document.get_document!(id)
      assert document.title == "Crêpes"
      assert document.parent_id == root_id
      assert Document.markdown(document) == "Farine, œufs, lait"

      assert id |> Document.list_tags() |> Enum.map(& &1.label) |> Enum.sort() == [
               "dessert",
               "rapide"
             ]
    end

    test "creates nothing for a key not planned, and drops its images",
         %{user: user, view: view} do
      plan_archive(view, ["Coffre/A.md"])
      {:ok, image} = Padocs.Files.upload(user, nil, Fixtures.image("plain.png"))

      render_hook(view, "import_archive_document", %{
        "key" => 7,
        "title" => "Intrus",
        "state" => import_state("x"),
        "file_ids" => [image.id]
      })

      assert_reply(view, reply)
      refute Map.has_key?(reply, :id)
      assert {:error, :not_found} = Padocs.Files.get_readable(user, image.id)
    end

    test "creates a document of the plan once", %{view: view} do
      plan_archive(view, ["Coffre/A.md"])

      render_hook(view, "import_archive_document", %{"key" => 0, "title" => "Coffre"})
      assert_reply(view, %{id: _})

      render_hook(view, "import_archive_document", %{"key" => 0, "title" => "Coffre"})
      assert_reply(view, reply)
      refute Map.has_key?(reply, :id)
    end

    test "a file not imported drops its images", %{user: user, view: view} do
      {:ok, image} = Padocs.Files.upload(user, nil, Fixtures.image("plain.png"))

      render_hook(view, "import_document", %{
        "name" => "x.docx",
        "state" => "not base64!",
        "file_ids" => [image.id]
      })

      assert_reply(view, %{})
      assert {:error, :not_found} = Padocs.Files.get_readable(user, image.id)
    end

    test "when done, reports what was imported and opens the root", %{user: user, view: view} do
      root = Fixtures.create_document!(user, %{title: "Coffre"})

      html =
        render_hook(view, "import_archive_done", %{
          "name" => "Coffre.zip",
          "root_id" => root.id,
          "imported" => 12,
          "left_out" => 3,
          "copied_images" => 1
        })

      assert html =~ "12 documents importés"
      assert html =~ "3 fichiers laissés de côté"
      assert html =~ "1 image externe copiée"
      assert_patch(view, ~p"/documents/#{root.id}")
      assert_push_event(view, "close_mobile_drawer", %{})
    end
  end

  describe "search modal" do
    setup %{conn: conn} do
      user = register_user()
      document = Fixtures.create_document!(user, %{title: "Notes"})
      {:ok, view, _html} = live(log_in(conn, user), ~p"/documents/#{document.id}")
      %{user: user, view: view}
    end

    # Indexes the documents changed so far, opens the modal and searches.
    defp search(view, query) do
      :ok = Document.SearchIndex.sync()
      view |> element("#search-button") |> render_click()
      view |> form("#search-modal-form", search: %{query: query}) |> render_change()
      # Searches run in the background
      render_async(view, 2_000)
    end

    test "results show where the words appear in the body", %{user: user, view: view} do
      document = Fixtures.create_document!(user, %{title: "Chez moi"})
      Document.History.append(document.id, state("Le chat dort"), "Le chat dort")

      search(view, "chat")

      assert has_element?(view, "#search-modal-query:not(.outline-none)")
      assert has_element?(view, "#search-results [role=option] p mark", "chat")
    end

    test "ignores the documents the user cannot read", %{user: user, view: view} do
      own = Fixtures.create_document!(user, %{title: "Mes chats"})
      hidden = Fixtures.create_document!(register_user(), %{title: "Leurs chats"})

      search(view, "chats")

      assert has_element?(view, "#search-results a[href='/documents/#{own.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{hidden.id}']")
    end

    test "a picked tag filters the results", %{user: user, view: view} do
      tagged = Fixtures.create_document!(user, %{title: "Crêpes"})
      other = Fixtures.create_document!(user, %{title: "Gaufres"})
      stranger = register_user()
      hidden = Fixtures.create_document!(stranger, %{title: "Leur recette"})
      {:ok, tag} = Document.add_tag(user, tagged.id, "Recettes")
      {:ok, _} = Document.add_tag(stranger, hidden.id, "Recettes cachées")

      search(view, "rec")
      assert has_element?(view, "#search-tag-#{tag.id}", "Recettes")
      refute has_element?(view, "#search-tags", "cachées")

      view |> element("#search-tag-#{tag.id}") |> render_click()

      assert has_element?(view, "#search-active-tag", "Recettes")
      refute has_element?(view, "#search-tags")
      assert has_element?(view, "#search-results a[href='/documents/#{tagged.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{other.id}']")

      view |> element("#search-clear-tag") |> render_click()

      refute has_element?(view, "#search-active-tag")
      # the empty field offers the scopes again
      assert has_element?(view, "#search-scopes")
    end

    test "a tag of a result becomes the filter, in place of the previous one",
         %{user: user, view: view} do
      both = Fixtures.create_document!(user, %{title: "Crêpes"})
      sweet = Fixtures.create_document!(user, %{title: "Gaufres"})
      quick = Fixtures.create_document!(user, %{title: "Omelette"})
      {:ok, recipes} = Document.add_tag(user, both.id, "Recettes")
      {:ok, _} = Document.add_tag(user, sweet.id, "Recettes")
      {:ok, fast} = Document.add_tag(user, both.id, "Rapide")
      {:ok, _} = Document.add_tag(user, quick.id, "Rapide")

      search(view, "crêpes")
      card_tag = "#card-tags-#{both.id}-#{recipes.id}"
      assert has_element?(view, "#{card_tag}[title]", "Recettes")

      view |> element(card_tag) |> render_click()
      render_async(view, 2_000)

      assert has_element?(view, "#search-active-tag", "Recettes")
      assert has_element?(view, "#search-results a[href='/documents/#{sweet.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{quick.id}']")

      view |> element("#card-tags-#{both.id}-#{fast.id}") |> render_click()
      render_async(view, 2_000)

      assert has_element?(view, "#search-active-tag", "Rapide")
      assert has_element?(view, "#search-results a[href='/documents/#{quick.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{sweet.id}']")
    end

    test "a tag the user cannot see does not filter", %{user: user, view: view} do
      own = Fixtures.create_document!(user, %{title: "Ma recette"})
      {:ok, visible} = Document.add_tag(user, own.id, "Recettes")
      stranger = register_user()
      hidden = Fixtures.create_document!(stranger, %{title: "Leur recette"})
      {:ok, secret} = Document.add_tag(stranger, hidden.id, "Secret")

      search(view, "recette")

      # A tag of a result, sent with the id of a tag the user cannot see
      view
      |> element("#card-tags-#{own.id}-#{visible.id}")
      |> render_click(%{"id" => secret.id})

      refute has_element?(view, "#search-active-tag")

      # The same click, with its own tag, filters
      view |> element("#card-tags-#{own.id}-#{visible.id}") |> render_click()
      assert has_element?(view, "#search-active-tag", "Recettes")
    end

    test "with a tag picked, a query searches the documents carrying it",
         %{user: user, view: view} do
      tagged = Fixtures.create_document!(user, %{title: "Crêpes au sucre"})
      other = Fixtures.create_document!(user, %{title: "Gaufres au sucre"})
      {:ok, tag} = Document.add_tag(user, tagged.id, "Recettes")

      search(view, "rec")
      view |> element("#search-tag-#{tag.id}") |> render_click()
      view |> form("#search-modal-form", search: %{query: "sucre"}) |> render_change()
      render_async(view, 2_000)

      assert has_element?(view, "#search-results a[href='/documents/#{tagged.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{other.id}']")
    end

    test "the empty modal offers the 4 most searched tags, then all of them by label",
         %{user: user, view: view} do
      document = Fixtures.create_document!(user, %{title: "Tagué"})

      tags =
        for label <- ~w(Épices Arbre Bleu Ciel Dune Feu) do
          {:ok, tag} = Document.add_tag(user, document.id, label)
          tag
        end

      feu = Enum.find(tags, &(&1.label == "Feu"))
      Document.record_tag_search(user, feu.id)

      view |> element("#search-button") |> render_click()

      assert labels(view) == ["Feu", "Arbre", "Bleu", "Ciel"]
      assert has_element?(view, "#search-more-tags")

      view |> element("#search-more-tags") |> render_click()

      assert labels(view) == ["Arbre", "Bleu", "Ciel", "Dune", "Épices", "Feu"]
      refute has_element?(view, "#search-more-tags")
    end

    test "picking a tag counts as a search of it", %{user: user, view: view} do
      document = Fixtures.create_document!(user, %{title: "Tagué"})
      for label <- ~w(Arbre Bleu), do: Document.add_tag(user, document.id, label)
      {:ok, bleu} = Document.add_tag(user, document.id, "Bleu")

      view |> element("#search-button") |> render_click()
      refute has_element?(view, "#search-more-tags")
      view |> element("#search-tag-#{bleu.id}") |> render_click()

      assert [%{label: "Bleu"} | _] = Document.top_tags(user, 2)
    end

    # The labels of the tags offered under the field, in order.
    defp labels(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#search-tags [id^=search-tag-]")
      |> Enum.map(&LazyHTML.text/1)
      |> Enum.map(&String.trim/1)
    end

    test "a search without match shows that nothing was found", %{view: view} do
      search(view, "chats AND (")

      assert has_element?(view, "#search-results-empty", "Aucun résultat")
    end
  end

  # The Yjs state of a BlockNote document holding one paragraph of `text`.
  defp state(text) do
    doc = Yex.Doc.new()

    doc
    |> Yex.Doc.get_xml_fragment("document-store")
    |> Yex.XmlFragment.push(
      Yex.XmlElementPrelim.new("blockGroup", [
        Yex.XmlElementPrelim.new("blockContainer", [
          Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from(text)])
        ])
      ])
    )

    Yex.encode_state_as_update!(doc)
  end

  describe "lists of the search modal" do
    setup %{conn: conn} do
      user = register_user()
      open = Fixtures.create_document!(user, %{title: "Ouvert"})
      %{conn: log_in(conn, user), user: user, open: open}
    end

    defp open_search(conn, document) do
      :ok = Document.SearchIndex.sync()
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      view |> element("#search-button") |> render_click()
      view
    end

    test "the empty field lists the recent documents, the last opened first",
         %{conn: conn, user: user, open: open} do
      older = Fixtures.create_document!(user, %{title: "Plus ancien"})
      never = Fixtures.create_document!(user, %{title: "Jamais ouvert"})
      Document.opened(user, older)

      view = open_search(conn, open)

      assert has_element?(view, "#search-scopes")
      refute has_element?(view, "#search-active-scope")
      assert has_element?(view, "#search-results a[href='/documents/#{open.id}']")
      assert has_element?(view, "#search-results a[href='/documents/#{older.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{never.id}']")

      # a query replaces the scopes
      view |> form("#search-modal-form", search: %{query: "jamais"}) |> render_change()
      refute has_element?(view, "#search-scopes")
    end

    test "own and shared documents", %{conn: conn, user: user, open: open} do
      other = register_user()
      shared = Fixtures.create_document!(other, %{title: "Le leur"})
      Fixtures.share!(other, shared, user, :viewer)

      view = open_search(conn, open)

      {:ok, tag} = Document.add_tag(user, open.id, "Recettes")

      view |> element("#search-scope-own") |> render_click()
      # in the field, like a tag
      assert has_element?(view, "#search-active-scope", "Mes documents")
      refute has_element?(view, "#search-scopes")
      # with their tags
      assert has_element?(
               view,
               ~s(#search-results #card-tags-#{open.id} [data-color="#{tag.color}"]),
               "Recettes"
             )

      assert has_element?(view, "#search-results a[href='/documents/#{open.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{shared.id}']")

      view |> element("#search-clear-scope") |> render_click()
      assert has_element?(view, "#search-scopes")
      view |> element("#search-scope-shared") |> render_click()
      assert has_element?(view, "#search-results a[href='/documents/#{shared.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{open.id}']")
    end

    test "a card shows two tags on small screens, a button unfolding the others",
         %{conn: conn, user: user, open: open} do
      for label <- ["Un", "Deux", "Trois", "Quatre"], do: Document.add_tag(user, open.id, label)

      view = open_search(conn, open)

      assert has_element?(view, "#card-tags-#{open.id} [data-extra-tag]", "Trois")
      # a button, not in the link to the document
      assert has_element?(view, "#card-tags-#{open.id} button#card-tags-#{open.id}-more", "+2")
      refute has_element?(view, "#search-results a #card-tags-#{open.id}-more")
    end

    test "a query searches in the scope picked", %{conn: conn, user: user, open: open} do
      other = register_user()
      shared = Fixtures.create_document!(other, %{title: "Recette partagée"})
      Fixtures.share!(other, shared, user, :viewer)
      own = Fixtures.create_document!(user, %{title: "Recette à moi"})
      gone = Fixtures.create_document!(user, %{title: "Recette jetée"})
      :ok = Document.trash_document(user, gone.id)

      view = open_search(conn, open)
      view |> element("#search-scope-shared") |> render_click()
      view |> form("#search-modal-form", search: %{query: "recette"}) |> render_change()
      render_async(view, 2_000)

      assert has_element?(view, "#search-active-scope", "Partagés avec moi")
      assert has_element?(view, "#search-results a[href='/documents/#{shared.id}']")
      refute has_element?(view, "#search-results a[href='/documents/#{own.id}']")

      view |> element("#search-clear-scope") |> render_click()
      render_async(view, 2_000)
      assert has_element?(view, "#search-results a[href='/documents/#{own.id}']")

      # in the trash, by title
      view |> form("#search-modal-form", search: %{query: ""}) |> render_change()
      view |> element("#search-scope-trash") |> render_click()
      view |> form("#search-modal-form", search: %{query: "jetée"}) |> render_change()
      assert has_element?(view, "#restore-#{gone.id}")
      view |> form("#search-modal-form", search: %{query: "autre"}) |> render_change()
      refute has_element?(view, "#restore-#{gone.id}")
    end

    test "a document put in the trash is restored from there",
         %{conn: conn, user: user, open: open} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{open.id}")

      assert {:error, {:live_redirect, %{to: "/documents"} = redirect}} =
               view |> element("#trash-button") |> render_click()

      assert {:error, :not_found} = Document.get_document(user, open.id)

      # The message links to the trash: /documents goes on to the last
      # document opened, the message along, with the search open on the trash
      {:error, {:live_redirect, redirect}} =
        follow_redirect({:error, {:live_redirect, redirect}}, conn)

      {:ok, view, _html} = follow_redirect({:error, {:live_redirect, redirect}}, conn)
      assert has_element?(view, "#flash-info a#flash-info-link[href='/documents?search=trash']")

      {:error, {:live_redirect, %{to: to}}} = live(conn, ~p"/documents?search=trash")
      assert to =~ "?search=trash"
      {:ok, view, _html} = live(conn, to)
      assert has_element?(view, "#search-panel #restore-#{open.id}")

      # closed, the address loses the parameter
      view |> element("#search-close") |> render_click()
      refute has_element?(view, "#search-panel")
      refute assert_patch(view) =~ "search="

      other = Fixtures.create_document!(user, %{title: "Autre"})
      view = open_search(conn, other)
      view |> element("#search-scope-trash") |> render_click()

      refute has_element?(view, "#search-results a[href='/documents/#{open.id}']")
      assert has_element?(view, "#restore-#{open.id}")

      view |> element("#restore-#{open.id}") |> render_click()

      refute has_element?(view, "#restore-#{open.id}")
      assert has_element?(view, "#flash-info", "restauré")
      assert {:ok, _} = Document.get_document(user, open.id)
      # back in the sidebar if under the open document: here, not shown
      refute has_element?(view, "#documents-#{open.id}")
    end

    test "the trash is emptied, or a document deleted for good",
         %{conn: conn, user: user, open: open} do
      first = Fixtures.create_document!(user, %{title: "Un"})
      second = Fixtures.create_document!(user, %{title: "Deux"})
      :ok = Document.trash_document(user, first.id)
      :ok = Document.trash_document(user, second.id)

      view = open_search(conn, open)
      view |> element("#search-scope-trash") |> render_click()

      view |> element("#purge-#{first.id}") |> render_click()
      refute has_element?(view, "#purge-#{first.id}")
      assert has_element?(view, "#purge-#{second.id}")

      view |> element("#search-empty-trash") |> render_click()
      refute has_element?(view, "#purge-#{second.id}")
      refute has_element?(view, "#search-empty-trash")
      assert Document.list_trash(user) == []
    end

    test "a viewer of the document cannot put it in the trash",
         %{user: user, open: open} do
      viewer = register_user()
      Fixtures.share!(user, open, viewer, :viewer)
      {:ok, view, _html} = live(log_in(build_conn(), viewer), ~p"/documents/#{open.id}")

      refute has_element?(view, "#trash-button")
    end

    test "another page showing a document put in the trash leaves it",
         %{conn: conn, user: user, open: open} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{open.id}")

      :ok = Document.trash_document(user, open.id)

      assert_redirect(view, ~p"/documents")
    end
  end

  describe "export" do
    setup %{conn: conn} do
      user = register_user()
      document = Fixtures.create_document!(user, %{title: "Rapport: final"})
      {:ok, view, _html} = live(log_in(conn, user), ~p"/documents/#{document.id}")
      %{view: view, document: document}
    end

    test "PDF, Markdown and Typst are downloaded from the server",
         %{view: view, document: document} do
      for format <- ["pdf", "md", "typ"] do
        assert has_element?(
                 view,
                 ~s(a#export-#{format}[download][href="/documents/#{document.id}/export/#{format}"])
               )
      end
    end

    test "Word and OpenDocument are made by the editor, which reports back",
         %{view: view} do
      view |> element("#export-docx") |> render_click()
      assert_push_event(view, "export_document", %{format: "docx", filename: "Rapport final"})

      view |> element("#export-odt") |> render_click()
      assert_push_event(view, "export_document", %{format: "odt"})

      editor = element(view, "[phx-hook=DocumentEditor]")
      render_hook(editor, "export_done", %{"format" => "docx", "missing_files" => 2})
      assert has_element?(view, "#flash-error", "2 images")

      render_hook(editor, "export_failed", %{"format" => "odt"})
      assert has_element?(view, "#flash-error", "L'export a échoué")
    end
  end

  describe "ordering sub-documents" do
    setup %{conn: conn} do
      owner = register_user()
      parent = Fixtures.create_document!(owner, %{title: "Projet"})

      [a, b, c] =
        for title <- ["A", "B", "C"] do
          {:ok, child} = Document.create_sub_document(owner, parent.id)
          {:ok, child} = Document.rename_document(owner, child, title)
          child
        end

      %{conn: log_in(conn, owner), owner: owner, parent: parent, a: a, b: b, c: c}
    end

    # The titles of the sub-documents of `parent` in the sidebar, in order.
    defp sidebar_order(view, parent) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#documents-#{parent.id} > ul > li > [data-document-row] a span.truncate")
      |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
    end

    test "the sidebar shows them in their order", %{conn: conn, parent: parent} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")
      assert sidebar_order(view, parent) == ["A", "B", "C"]
    end

    test "a document dropped before or after another takes its place",
         %{conn: conn, parent: parent, a: a, c: c} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      view
      |> element("#documents-tree")
      |> render_hook("place_document", %{"id" => c.id, "sibling_id" => a.id, "place" => "before"})

      assert sidebar_order(view, parent) == ["C", "A", "B"]

      view
      |> element("#documents-tree")
      |> render_hook("place_document", %{"id" => c.id, "sibling_id" => a.id, "place" => "after"})

      assert sidebar_order(view, parent) == ["A", "C", "B"]
    end

    test "an order changed on another page shows",
         %{conn: conn, owner: owner, parent: parent, a: a, b: b} do
      {:ok, view, _html} = live(conn, ~p"/documents/#{parent.id}")

      {:ok, _} = Document.place_document(owner, b.id, a.id, :before)

      assert sidebar_order(view, parent) == ["B", "A", "C"]
    end

    test "the rows say what they allow", %{owner: owner, parent: parent, a: a} do
      editor = register_user()
      Fixtures.share!(owner, parent, editor, :editor)
      {:ok, view, _html} = live(log_in(build_conn(), editor), ~p"/documents/#{parent.id}")

      # the open document heads the sidebar: nothing goes before or after it
      refute has_element?(view, "#documents-#{parent.id} > [data-in-order]")
      # its sub-documents: the editor orders them, without moving them elsewhere
      assert has_element?(view, ~s(#documents-#{a.id} > [data-in-order][draggable="true"]))
      refute has_element?(view, "#documents-#{a.id} > [data-can-move]")
    end

    test "refused for a viewer", %{owner: owner, parent: parent, a: a, c: c} do
      viewer = register_user()
      Fixtures.share!(owner, parent, viewer, :viewer)
      {:ok, view, _html} = live(log_in(build_conn(), viewer), ~p"/documents/#{parent.id}")

      refute has_element?(view, ~s(#documents-#{a.id} > [draggable="true"]))

      view
      |> element("#documents-tree")
      |> render_hook("place_document", %{"id" => c.id, "sibling_id" => a.id, "place" => "before"})

      assert has_element?(view, "#flash-error")
      assert sidebar_order(view, parent) == ["A", "B", "C"]
    end
  end

  describe "security guards" do
    test "resolve_users only returns emails of users with access to the open document", %{
      conn: conn
    } do
      owner = register_user()
      collaborator = register_user()
      stranger = register_user()
      document = Fixtures.create_document!(owner, %{title: "Privé"})
      Fixtures.share!(owner, document, collaborator, :viewer)

      {:ok, view, _html} = live(log_in(conn, collaborator), ~p"/documents/#{document.id}")

      render_hook(view, "resolve_users", %{
        "ids" => [owner.id, collaborator.id, stranger.id]
      })

      assert_reply(view, %{users: users})
      resolved_ids = MapSet.new(users, & &1.id)
      assert owner.id in resolved_ids
      assert collaborator.id in resolved_ids
      refute stranger.id in resolved_ids

      render_hook(view, "resolve_users", %{"ids" => "not-a-list"})
      assert_reply(view, %{users: []})
    end

    test "a viewer cannot open move, share or tag UI via raw events", %{conn: conn} do
      owner = register_user()
      viewer = register_user()
      document = Fixtures.create_document!(owner, %{title: "Lecture seule"})
      Fixtures.share!(owner, document, viewer, :viewer)

      {:ok, view, _html} = live(log_in(conn, viewer), ~p"/documents/#{document.id}")

      render_hook(view, "open_move", %{})
      refute has_element?(view, "#move-modal")

      render_hook(view, "toggle_share", %{})
      refute has_element?(view, "#share-modal")

      render_hook(view, "open_tag_form", %{})
      refute has_element?(view, "#tag-form")
    end

    test "update_title rejects overly long titles", %{conn: conn} do
      owner = register_user()
      document = Fixtures.create_document!(owner, %{title: "Court"})

      {:ok, view, _html} = live(log_in(conn, owner), ~p"/documents/#{document.id}")

      render_hook(view, "update_title", %{"title" => String.duplicate("a", 501)})
      assert has_element?(view, "#flash-error")
      assert {:ok, %{title: "Court"}} = Document.get_document(owner, document.id)
    end
  end
end
