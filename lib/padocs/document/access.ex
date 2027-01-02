defmodule Padocs.Document.Access do
  @moduledoc """
  The rights on a document, kept by its DocServer while it runs (see
  `YPhoenix.Access`): the role of each user, those of the document and those
  it inherits from its ancestors (see `Padocs.Document.access_rights/1`),
  loaded in one query then updated by the changes `Padocs.Document`
  broadcasts on `Padocs.Document.members_topic/1`. A document in the trash
  has none.

  The roles include the editors through a link to write (see
  `Padocs.Document.ShareLink`), on the document or an ancestor.

  The actor joining is a user, or `{:public, token}` for anyone opening the
  document's link to read (see `PadocsWeb.PublicDocumentLive`): they read it
  while `token` is its link's; a link renewed or removed sends them away.

  A change of the links, or of who received them, is broadcast as
  `{:access_reloaded, document_id}`: all is read again.
  """
  @behaviour YPhoenix.Access

  alias Padocs.Document
  alias Padocs.Document.Policy

  @impl true
  def init(document_id) do
    # Subscribed first, so that a change made while loading is not missed.
    Phoenix.PubSub.subscribe(Padocs.PubSub, Document.members_topic(document_id))

    case Document.access_rights(document_id) do
      {:ok, roles} ->
        {:ok,
         %{
           document_id: document_id,
           roles: roles,
           public_token: Document.read_link_token(document_id)
         }}

      :error ->
        :not_found
    end
  end

  @impl true
  def permission(%{public_token: token}, {:public, token}) when is_binary(token), do: :read
  def permission(_rights, {:public, _token}), do: :none

  def permission(%{roles: roles}, user) do
    role = Map.get(roles, user.id)

    cond do
      Policy.can?(role, :write) -> :write
      Policy.can?(role, :read) -> :read
      true -> :none
    end
  end

  # `role` is the user's role on the document now, whether the change was on
  # it or on an ancestor.
  @impl true
  def handle_info(
        {:member_changed, document_id, user_id, role},
        %{document_id: document_id} = rights
      ) do
    roles =
      if role,
        do: Map.put(rights.roles, user_id, role),
        else: Map.delete(rights.roles, user_id)

    {:ok, %{rights | roles: roles}}
  end

  # Put in the trash, where it has no role nor link, or restored; a link
  # given, renewed, removed, accepted or left.
  def handle_info({:access_reloaded, document_id}, %{document_id: document_id} = rights) do
    case Document.access_rights(document_id) do
      {:ok, roles} ->
        {:ok, %{rights | roles: roles, public_token: Document.read_link_token(document_id)}}

      :error ->
        {:ok, %{rights | roles: %{}, public_token: nil}}
    end
  end

  def handle_info(_msg, _rights), do: :ignore
end
