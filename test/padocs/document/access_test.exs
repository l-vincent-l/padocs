defmodule Padocs.Document.AccessTest do
  @moduledoc "The rights a DocServer keeps (`YPhoenix.Access`), with the links of ADR 0014."
  use Padocs.DataCase

  alias Padocs.Document
  alias Padocs.Document.Access
  alias Padocs.Fixtures

  defp register_user, do: Fixtures.confirmed_user()

  setup do
    owner = register_user()
    %{owner: owner, document: Fixtures.create_document!(owner, %{title: "Serveur"})}
  end

  test "the editors through a link write, the readers of the link to read read", %{
    owner: owner,
    document: document
  } do
    editor = register_user()
    Fixtures.join_write_link!(editor, Fixtures.write_link!(owner, document))
    token = Fixtures.read_link!(owner, document)

    assert {:ok, rights} = Access.init(document.id)
    assert Access.permission(rights, owner) == :write
    assert Access.permission(rights, editor) == :write
    assert Access.permission(rights, register_user()) == :none
    assert Access.permission(rights, {:public, token}) == :read
    assert Access.permission(rights, {:public, "other"}) == :none
  end

  test "the token of the link to write reads nothing", %{owner: owner, document: document} do
    token = Fixtures.write_link!(owner, document)

    assert {:ok, rights} = Access.init(document.id)
    assert Access.permission(rights, {:public, token}) == :none
  end

  test "the links changed are read again", %{owner: owner, document: document} do
    editor = register_user()
    Fixtures.join_write_link!(editor, Fixtures.write_link!(owner, document))
    token = Fixtures.read_link!(owner, document)
    {:ok, rights} = Access.init(document.id)

    :ok = Document.disable_link(owner, document.id, :editor)
    new = Fixtures.read_link!(owner, document)

    assert {:ok, rights} = Access.handle_info({:access_reloaded, document.id}, rights)
    assert Access.permission(rights, editor) == :none
    assert Access.permission(rights, {:public, token}) == :none
    assert Access.permission(rights, {:public, new}) == :read
  end

  test "the messages of other documents are ignored", %{document: document} do
    {:ok, rights} = Access.init(document.id)

    assert Access.handle_info({:access_reloaded, Ecto.UUID.generate()}, rights) == :ignore
    assert Access.handle_info({:share_links_changed, document.id}, rights) == :ignore
  end
end
