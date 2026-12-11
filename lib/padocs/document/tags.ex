defmodule Padocs.Document.Tags do
  @moduledoc """
  Tagging documents, listing/searching visible tags, and cleaning up unused
  tags.
  """
  import Ecto.Query

  alias Padocs.Document.{Queries, Tag, TagDocument, TagSearch, YPersistence}
  alias Padocs.SqliteRepo, as: Repo

  @doc """
  The tags of the document of `id`, by label. Whether the user may read it is
  checked beforehand (see `Padocs.Document.get_document/2`).
  """
  def list_tags(document_id) do
    Repo.all(
      from t in Tag,
        join: l in TagDocument,
        on: l.tag_id == t.id,
        where: l.document_id == ^document_id
    )
    |> Tag.sort_by_label()
  end

  @doc "`documents` with their `tags`, each's by label, in two queries."
  def with_tags([]), do: []

  def with_tags(documents) do
    tags =
      Repo.all(
        from t in Tag,
          join: l in TagDocument,
          on: l.tag_id == t.id,
          where: l.document_id in ^Enum.map(documents, & &1.id),
          select: {l.document_id, t}
      )
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for document <- documents,
        do: %{document | tags: Tag.sort_by_label(Map.get(tags, document.id, []))}
  end

  @doc "The tags `user` can see, by label: those of the documents they can read."
  def visible_tags(user), do: user |> visible_tags_query() |> Repo.all() |> Tag.sort_by_label()

  @doc """
  Among the tags `user` can see, those whose label contains `query`, whatever
  its case; by label, at most 8.
  """
  def search_tags(user, query) do
    user
    |> visible_tags_query()
    |> where([tag: t], fragment("instr(?, ?) > 0", t.key, ^Tag.key(String.trim(query))))
    |> limit(8)
    |> Repo.all()
    |> Tag.sort_by_label()
  end

  @doc """
  The first `limit` tags `user` can see: those they searched the most (see
  `record_tag_search/2`), then those on the most documents they can read, then
  by label.
  """
  def top_tags(user, limit) do
    Queries.readable_by(user)
    |> join(:inner, [document: d], l in TagDocument, as: :link, on: l.document_id == d.id)
    |> join(:inner, [link: l], t in Tag, as: :tag, on: t.id == l.tag_id)
    |> join(:left, [tag: t], s in TagSearch,
      as: :search,
      on: s.tag_id == t.id and s.user_id == ^user.id
    )
    |> group_by([tag: t], t.id)
    |> order_by([link: l, tag: t, search: s],
      desc: coalesce(max(s.count), 0),
      desc: count(l.document_id),
      asc: t.key
    )
    |> limit(^limit)
    |> select([tag: t], t)
    |> Repo.all()
  end

  @doc "Counts a search of the documents of `tag_id` by `user`, for `top_tags/2`."
  def record_tag_search(user, tag_id) do
    now = DateTime.utc_now()

    Repo.insert!(%TagSearch{user_id: user.id, tag_id: tag_id, searched_at: now},
      on_conflict: [inc: [count: 1], set: [searched_at: now]],
      conflict_target: [:user_id, :tag_id]
    )

    :ok
  end

  @doc """
  The documents `user` can read that carry the tag of `tag_id`, last updated
  first, with their `role` on each.
  """
  def list_documents_tagged(user, tag_id) do
    Queries.readable_by(user)
    |> join(:inner, [document: d], l in TagDocument,
      on: l.document_id == d.id and l.tag_id == ^tag_id
    )
    |> order_by(desc: :updated_at)
    |> Queries.with_roles()
  end

  @doc """
  Puts the tag of `label` on a document that `user` can write, creating the tag
  if no document has it yet. `{:document_tags_changed, document_id}` is
  broadcast on `YPersistence.topic/1`.
  """
  def add_tag(document_id, user, label) do
    case Tag.normalize_label(label) do
      nil ->
        {:error, :invalid}

      label ->
        with {:ok, tag} <-
               Queries.authorized(document_id, user, :write, fn document ->
                 tag = get_or_create_tag(label)

                 Repo.insert!(%TagDocument{document_id: document.id, tag_id: tag.id},
                   on_conflict: :nothing
                 )

                 {:ok, tag}
               end) do
          broadcast_tags_changed(document_id)
          {:ok, tag}
        end
    end
  end

  @doc """
  Takes a tag off a document that `user` can write; the tag is deleted with its
  last document. Broadcast as `add_tag/3`.
  """
  def remove_tag(document_id, user, tag_id) do
    with {:ok, tag_id} <- Ecto.UUID.cast(tag_id),
         {:ok, _} <-
           Queries.authorized(document_id, user, :write, fn document ->
             {deleted, _} =
               Repo.delete_all(
                 from l in TagDocument,
                   where: l.document_id == ^document.id and l.tag_id == ^tag_id
               )

             if deleted > 0 do
               Repo.delete_all(
                 from t in Tag,
                   where:
                     t.id == ^tag_id and
                       not exists(from l in TagDocument, where: l.tag_id == ^tag_id)
               )
             end

             {:ok, tag_id}
           end) do
      broadcast_tags_changed(document_id)
      :ok
    else
      :error -> {:error, :not_found}
      error -> error
    end
  end

  @doc """
  Normalizes and deduplicates raw tag `labels` outside of any write
  transaction, returning a list of `{key, label}` pairs for
  `insert_prepared_tags_in_tx/2`.
  """
  def prepare_tags(labels) when is_list(labels) do
    labels
    |> Enum.reduce(%{}, fn raw, acc ->
      case Tag.normalize_label(raw) do
        nil -> acc
        label -> Map.put_new(acc, Tag.key(label), label)
      end
    end)
    |> Map.to_list()
  end

  def prepare_tags(_labels), do: []

  @doc """
  Attaches pre-normalized `{key, label}` pairs to `document_id` inside an
  existing write transaction (used by `Padocs.Document.import_document/5`).
  """
  def insert_prepared_tags_in_tx(_document_id, []), do: :ok

  def insert_prepared_tags_in_tx(document_id, prepared) when is_list(prepared) do
    now = DateTime.utc_now()

    for chunk <- Enum.chunk_every(prepared, 500) do
      tag_rows =
        for {key, label} <- chunk do
          %{
            id: Ecto.UUID.generate(),
            label: label,
            key: key,
            color: Tag.color_for(label),
            inserted_at: now,
            updated_at: now
          }
        end

      Repo.insert_all(Tag, tag_rows, on_conflict: :nothing, conflict_target: :key)

      keys = Enum.map(chunk, &elem(&1, 0))
      tag_ids = Repo.all(from t in Tag, where: t.key in ^keys, select: t.id)

      link_rows =
        for tag_id <- tag_ids,
            do: %{document_id: document_id, tag_id: tag_id, inserted_at: now}

      Repo.insert_all(TagDocument, link_rows, on_conflict: :nothing)
    end

    :ok
  end

  @doc "Deletes tags that are no longer linked to any document."
  def delete_unused_tags do
    Repo.delete_all(
      from t in Tag,
        as: :tag,
        where: not exists(from l in TagDocument, where: l.tag_id == parent_as(:tag).id)
    )
  end

  defp visible_tags_query(user) do
    Queries.readable_by(user)
    |> join(:inner, [document: d], l in TagDocument, as: :link, on: l.document_id == d.id)
    |> join(:inner, [link: l], t in Tag, as: :tag, on: t.id == l.tag_id)
    |> distinct(true)
    |> order_by([tag: t], t.key)
    |> select([tag: t], t)
  end

  # Concurrent creations of the same tag: the first one wins.
  defp get_or_create_tag(label) do
    key = Tag.key(label)

    Repo.insert!(%Tag{label: label, key: key, color: Tag.color_for(label)},
      on_conflict: :nothing,
      conflict_target: :key
    )

    Repo.get_by!(Tag, key: key)
  end

  defp broadcast_tags_changed(document_id) do
    Phoenix.PubSub.broadcast(
      Padocs.PubSub,
      YPersistence.topic(document_id),
      {:document_tags_changed, document_id}
    )
  end
end
