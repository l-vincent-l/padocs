defmodule PadocsWeb.DocumentLiveShareLinksTest do
  @moduledoc "The links of the share panel, for those who may share (see ADR 0014)."
  use PadocsWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Padocs.{Document, Fixtures}

  setup %{conn: conn} do
    owner = Fixtures.confirmed_user()
    document = Fixtures.create_document!(owner, %{title: "Notes"})
    %{conn: Fixtures.log_in(conn, owner), owner: owner, document: document}
  end

  defp open_share(conn, document) do
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
    view |> element("#share-button") |> render_click()
    view
  end

  test "two cards, a link to read and a link to write", %{conn: conn, document: document} do
    view = open_share(conn, document)

    assert has_element?(view, "#share-links #read-link #read-link-enable")
    assert has_element?(view, "#share-links #write-link #write-link-enable")
    refute has_element?(view, "#public-link")
    refute has_element?(view, "#link-editors")
  end

  test "the owner creates, renews and removes the link to write", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    view = open_share(conn, document)

    view |> element("#write-link-enable") |> render_click()
    {:ok, %{editor: %{token: token}, viewer: nil}} = Document.share_links(owner, document.id)
    assert has_element?(view, "#write-link-url[value$='/w/#{token}']")
    assert has_element?(view, "#write-link-copy[phx-hook][data-target='#write-link-url']")
    assert has_element?(view, "#link-editors #link-editors-empty")
    # the link to read is independent
    assert has_element?(view, "#read-link-enable")

    view |> element("#write-link-regenerate") |> render_click()
    {:ok, %{editor: %{token: new}}} = Document.share_links(owner, document.id)
    assert new != token
    assert has_element?(view, "#write-link-url[value$='/w/#{new}']")

    view |> element("#write-link-disable") |> render_click()
    assert {:ok, %{editor: nil}} = Document.share_links(owner, document.id)
    refute has_element?(view, "#write-link-url")
    assert has_element?(view, "#write-link-enable")
  end

  test "the editors through the link, the last arrived first, then how many more", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    token = Fixtures.write_link!(owner, document)
    unconfirmed = Fixtures.register_user()
    Fixtures.join_write_link!(unconfirmed, token)
    confirmed = for _ <- 1..10, do: Fixtures.confirmed_user()
    for user <- confirmed, do: Fixtures.join_write_link!(user, token)

    view = open_share(conn, document)

    assert has_element?(view, "#link-editors", "(11)")
    assert has_element?(view, "#link-editors-more")
    # the 10 last: not the first arrived
    for user <- confirmed, do: assert(has_element?(view, "#link-editors-list", user.email))
    refute has_element?(view, "#link-editors-list", unconfirmed.email)

    # the renewal's confirmation says how many lose their access
    assert has_element?(view, "#write-link-regenerate[data-confirm*='11']")
    assert has_element?(view, "#write-link-disable[data-confirm*='11']")
  end

  test "an unconfirmed account is marked", %{conn: conn, owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)
    unconfirmed = Fixtures.register_user()
    Fixtures.join_write_link!(unconfirmed, token)

    view = open_share(conn, document)

    assert has_element?(view, "#link-editors-list [id$='-unconfirmed']")
    refute has_element?(view, "#link-editors-more")
  end

  test "someone joining shows at once, not among the members", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    token = Fixtures.write_link!(owner, document)
    view = open_share(conn, document)
    assert has_element?(view, "#link-editors", "(0)")

    user = Fixtures.confirmed_user()
    Fixtures.join_write_link!(user, token)

    assert has_element?(view, "#link-editors", "(1)")
    assert has_element?(view, "#link-editors-list", user.email)
    refute has_element?(view, "#members", user.email)
    refute has_element?(view, "#inherited-accesses")
  end

  test "a sub-document shows the link to write it inherits", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    Fixtures.join_write_link!(Fixtures.confirmed_user(), Fixtures.write_link!(owner, document))

    view = open_share(conn, child)

    assert has_element?(view, "#inherited-write-link", "Notes")

    assert has_element?(
             view,
             "#inherited-write-link-from[href='/documents/#{document.id}?share=1']"
           )

    # its own link to write, apart
    assert has_element?(view, "#write-link-enable")

    # to the parent's share panel
    view |> element("#inherited-write-link-from") |> render_click()
    assert_patch(view, ~p"/documents/#{document.id}?share=1")
    assert has_element?(view, "#share-panel")
    assert has_element?(view, "#write-link-url")
  end

  test "inherited write link updates live when an ancestor's link changes", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, child} = Document.create_sub_document(owner, document.id)
    _token = Fixtures.write_link!(owner, document)

    view = open_share(conn, child)
    assert has_element?(view, "#inherited-write-link", "Notes")

    # Disabled in another tab (even with zero editors): notice disappears live
    :ok = Document.disable_link(owner, document.id, :editor)
    refute has_element?(view, "#inherited-write-link")

    # Re-enabled in another tab: notice reappears live
    token = Fixtures.write_link!(owner, document)
    assert has_element?(view, "#inherited-write-link", "Notes")

    # Someone joins the ancestor's link: editors count updates live
    Fixtures.join_write_link!(Fixtures.confirmed_user(), token)
    assert has_element?(view, "#inherited-write-link", "1")
  end

  test "?share=1 opens the panel, for who may share only", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}?share=1")
    assert has_element?(view, "#share-panel")

    viewer = Fixtures.confirmed_user()
    Fixtures.share!(owner, document, viewer, :viewer)
    conn = build_conn() |> Fixtures.log_in(viewer)
    {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}?share=1")
    refute has_element?(view, "#share-panel")
  end

  describe "the badge of the link to read" do
    test "shows to who can edit while the document has one", %{
      conn: conn,
      owner: owner,
      document: document
    } do
      {:ok, view, _html} = live(conn, ~p"/documents/#{document.id}")
      refute has_element?(view, "#public-badge-doc")

      # made on another page
      _token = Fixtures.read_link!(owner, document)
      assert has_element?(view, "#public-badge-doc")

      :ok = Document.disable_link(owner, document.id, :viewer)
      refute has_element?(view, "#public-badge-doc")

      # from the panel
      view |> element("#share-button") |> render_click()
      view |> element("#read-link-enable") |> render_click()
      assert has_element?(view, "#public-badge-doc")
    end

    test "not to a viewer", %{owner: owner, document: document} do
      _token = Fixtures.read_link!(owner, document)
      viewer = Fixtures.confirmed_user()
      Fixtures.share!(owner, document, viewer, :viewer)
      editor = Fixtures.confirmed_user()
      Fixtures.share!(owner, document, editor, :editor)

      {:ok, view, _html} =
        live(build_conn() |> Fixtures.log_in(viewer), ~p"/documents/#{document.id}")

      refute has_element?(view, "#public-badge-doc")

      {:ok, view, _html} =
        live(build_conn() |> Fixtures.log_in(editor), ~p"/documents/#{document.id}")

      assert has_element?(view, "#public-badge-doc")
    end
  end
end
