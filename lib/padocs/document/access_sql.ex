defmodule Padocs.Document.AccessSQL do
  @moduledoc """
  The SQL walking up the ancestors of a document to read a user's access to
  it (see ADR 0023), as query macros: the same sources of roles everywhere,
  the owner, the members (`memberships`) and the links to write received
  (`received_links` of a `share_links` of role `editor`, see ADR 0014).

  Each macro takes the document's `id`, `parent_id` and `owner_id` columns,
  and the user's id (e.g. `^user.id`), and is used in an Ecto query (import
  this module):

    * `rank_up/4`, the user's best rank on the document (3 owner, 2 editor,
      1 viewer), `NULL` without access;
    * `readable_up/4`, whether they can read it;
    * `linked_up/4`, whether they reach it through a link to write received.

  SQLite's two-argument `max(a, b)` is `NULL` when either is: each source is
  `coalesce`d to 0, and the best rank made `NULL` again by `nullif`.
  """

  @up """
  WITH RECURSIVE up(id, parent_id, owner_id) AS (
    SELECT ?, ?, ?
    UNION ALL
    SELECT p.id, p.parent_id, p.owner_id FROM documents AS p JOIN up ON p.id = up.parent_id
  )
  """

  @linked """
  SELECT 1 FROM received_links AS r
  JOIN share_links AS s ON s.id = r.link_id
  WHERE s.document_id = up.id AND s.role = 'editor' AND r.user_id = ?
  """

  @rank """
  CASE
    WHEN up.owner_id = ? THEN 3
    ELSE max(
      coalesce((SELECT CASE m.role WHEN 'editor' THEN 2 WHEN 'viewer' THEN 1 END
                FROM memberships AS m WHERE m.document_id = up.id AND m.user_id = ?), 0),
      coalesce((SELECT 2 FROM received_links AS r
                JOIN share_links AS s ON s.id = r.link_id
                WHERE s.document_id = up.id AND s.role = 'editor' AND r.user_id = ?), 0)
    )
  END
  """

  @rank_up "(" <> @up <> "SELECT nullif(max(" <> @rank <> "), 0) FROM up)"

  @readable_up "EXISTS (" <>
                 @up <>
                 """
                 SELECT 1 FROM up
                 WHERE up.owner_id = ?
                   OR EXISTS (SELECT 1 FROM memberships AS m WHERE m.document_id = up.id AND m.user_id = ?)
                   OR EXISTS (
                 """ <> @linked <> "))"

  @linked_up "EXISTS (" <> @up <> "SELECT 1 FROM up WHERE EXISTS (" <> @linked <> "))"

  @doc "The best rank of the user of `user_id` on the document, `NULL` without access."
  defmacro rank_up(id, parent_id, owner_id, user_id) do
    quote do
      fragment(
        unquote(@rank_up),
        unquote(id),
        unquote(parent_id),
        unquote(owner_id),
        unquote(user_id),
        unquote(user_id),
        unquote(user_id)
      )
    end
  end

  @doc "Whether the user of `user_id` can read the document (not checking the trash)."
  defmacro readable_up(id, parent_id, owner_id, user_id) do
    quote do
      fragment(
        unquote(@readable_up),
        unquote(id),
        unquote(parent_id),
        unquote(owner_id),
        unquote(user_id),
        unquote(user_id),
        unquote(user_id)
      )
    end
  end

  @doc """
  Whether the user of `user_id` received a link to write the document or one
  of its ancestors.
  """
  defmacro linked_up(id, parent_id, owner_id, user_id) do
    quote do
      fragment(
        unquote(@linked_up),
        unquote(id),
        unquote(parent_id),
        unquote(owner_id),
        unquote(user_id)
      )
    end
  end
end
