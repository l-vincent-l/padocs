defmodule Padocs.Document.Search do
  @moduledoc """
  Full-text search in the documents' titles and bodies, with SQLite's FTS5.

  The index is in the database, next to the documents (see the migration
  `AddSearchIndex`): `Padocs.Document.SearchIndex` indexes again the
  documents that changed (`index_documents/1`). The accesses and the tags
  are read from their tables, so that the index needs no change when they
  do. The text of each body is kept beside the index, to cut the snippets of
  the results from it.

  A search is one query: FTS5 gives the matches best first, and SQLite
  keeps the first 20 the user can read, walking up the ancestors of each
  (`Padocs.Document.readable/2`), rather than listing all those they can
  read (see ADR 0020).

  Titles and bodies are analyzed as French, here rather than by an FTS5
  tokenizer, which would be a C extension to load, impossible on a libSQL
  server (see `analyze/1`): words are reduced to their stem ("statut" finds
  "statuts") and accents are ignored ("ecole" finds "école"). The snippets
  mark the words found that way.

  A query is a list of words, any of which a document must contain, the
  best matches first; `"words in quotes"` must follow each other, and a word
  after `-` must not be there. The last word of a query, which may be being
  typed, also finds the words it starts ("associa" finds "association").
  """
  import Ecto.Query
  import Padocs.Document.AccessSQL

  alias Padocs.Document
  alias Padocs.Document.{Queries, SearchDocument, Snippet, TagDocument}
  alias Padocs.SqliteRepo, as: Repo

  @limit 20
  # Longer words are not indexed (identifiers, links...), as their stems
  # would only grow the index
  @max_word_bytes 40
  # Shorter, a word being typed would find too many words
  @prefix_min_length 2
  # The documents read from the database at a time when indexing them all
  @chunk_size 100

  @doc """
  The documents `user` can read matching `query`, best match first, with in
  their `snippet` the fragment of their body around the words of the query
  (see `Padocs.Document.Snippet`), `nil` when only the title matches. A
  query of no word matches nothing. With `tag_id`, only among the documents
  carrying that tag; with `root_id`, only in the tree under that document,
  itself included.
  """
  def search(user, query, tag_id \\ nil, root_id \\ nil) do
    with {:ok, terms, match} <- parse(query) do
      for {document, text, rank} <- hits(match, user, tag_id, root_id),
          do: %{document | role: Queries.role(rank), snippet: Snippet.segments(text, terms)}
    else
      :none -> []
    end
  end

  # `{document, text, rank}` of the best matches among the documents `user` can
  # read. Ranked by FTS5, the matches come best first: SQLite stops at the
  # 20th readable, the others neither sorted nor checked.
  defp hits(match, user, tag_id, root_id) do
    from(s in SearchDocument,
      join: i in "search_index",
      on: i.rowid == s.id,
      join: d in Document.Document,
      as: :document,
      on: d.id == s.document_id,
      where: fragment("? MATCH ?", i.search_index, ^match),
      order_by: i.rank,
      limit: @limit,
      select:
        {struct(d, ^Document.listed_fields()), s.text,
         rank_up(d.id, d.parent_id, d.owner_id, ^user.id)}
    )
    |> Document.readable(user)
    |> tagged(tag_id)
    |> within(root_id)
    |> Repo.all()
  end

  defp within(query, nil), do: query
  defp within(query, root_id), do: Document.in_subtree(query, root_id)

  defp tagged(query, nil), do: query

  defp tagged(query, tag_id) do
    case Ecto.UUID.cast(tag_id) do
      {:ok, tag_id} ->
        tagged = from t in TagDocument, where: t.tag_id == ^tag_id, select: t.document_id
        where(query, [s], s.document_id in subquery(tagged))

      :error ->
        where(query, false)
    end
  end

  ## The query

  # `{:ok, terms, match}`: the terms the snippets look for, `{stem, :word |
  # :prefix}`, and the FTS5 query; `:none` without a word to look for.
  # Apostrophes separate words ("l'association"), as in the indexed text.
  defp parse(query) do
    parts =
      Regex.scan(~r/(-?)(?:"([^"]*)"?|([^\s"]+))/u, String.replace(query, ["'", "’"], " "))

    {included, excluded} =
      parts
      |> Enum.map(fn
        [_, sign, phrase] -> {sign, analyze(phrase), :phrase}
        [_, sign, "", word] -> {sign, analyze(word), word}
      end)
      |> Enum.reject(fn {_sign, stems, _source} -> stems == [] end)
      |> Enum.split_with(fn {sign, _stems, _source} -> sign == "" end)

    case included do
      [] ->
        :none

      _ ->
        prefix = prefix(List.last(parts), List.last(included))
        phrases = Enum.map(included, fn {_, stems, _} -> phrase(stems) end)

        # In FTS5, NOT binds tighter than OR: parenthesize the disjunction so
        # `a b -c` parses as `(a OR b) NOT c`, not `a OR (b NOT c)`.
        included_match = "(" <> Enum.join(phrases ++ prefix_match(prefix), " OR ") <> ")"

        match =
          included_match <>
            Enum.map_join(excluded, fn {_, stems, _} -> " NOT " <> phrase(stems) end)

        words = for {_, stems, _} <- included, stem <- stems, do: {stem, :word}
        {:ok, Enum.uniq(words ++ Enum.map(prefix, &{&1, :prefix})), "(" <> match <> ")"}
    end
  end

  # The stem the last word starts, if it is the last of the query and a
  # plain word: neither excluded nor quoted, of letters and digits only.
  # Analyzed like the indexed words, whose stems it starts ("associa" gives
  # "associ", the stem of "association"); a word whose stem is not its start
  # is not found that way ("chevau", "cheval" for "chevaux").
  defp prefix([_, "", "", word], {"", [stem], word}) do
    if String.match?(word, ~r/^[\p{L}\p{N}]+$/u) and String.length(stem) >= @prefix_min_length,
      do: [stem],
      else: []
  end

  defp prefix(_part, _included), do: []

  defp prefix_match(prefix), do: Enum.map(prefix, &(phrase([&1]) <> "*"))

  # Stems are letters and digits: nothing to escape
  defp phrase(stems), do: ~s("#{Enum.join(stems, " ")}")

  ## Indexing, by SearchIndex

  @doc """
  Indexes again the documents of `ids`, as they are now in the database:
  those deleted for good are only removed from the index. `:ok`, or
  `{:error, reason}`.
  """
  def index_documents([]), do: :ok

  def index_documents(ids) do
    # Prepare texts and stems outside the write transaction (chunked to stay
    # well under SQLite's parameter limit), then commit all chunks atomically
    # in one transaction (ADR 0020).
    chunks =
      for chunk <- Enum.chunk_every(ids, @chunk_size) do
        documents =
          for {document, text} <- Document.list_documents_with_text(chunk) do
            {document, text, stems(document.title || ""), stems(text)}
          end

        found = for {document, _, _, _} <- documents, do: document.id
        {chunk, documents, chunk -- found}
      end

    Repo.transact(fn ->
      for {chunk, documents, missing} <- chunks do
        # the stems of the indexed documents, then the rows of those deleted
        Repo.query!(
          "DELETE FROM search_index WHERE rowid IN (SELECT id FROM search_documents WHERE document_id IN (SELECT value FROM json_each(?)))",
          [Jason.encode!(chunk)]
        )

        if missing != [] do
          Repo.delete_all(from s in SearchDocument, where: s.document_id in ^missing)
        end

        add(documents)
      end

      {:ok, ids}
    end)
    |> case do
      {:ok, _ids} -> :ok
      error -> error
    end
  end

  @doc """
  Indexes the documents changed since they were indexed, or never indexed,
  and removes from the index those deleted for good: after a start, for the
  changes the last run had not indexed yet, and the documents deleted with
  their parent.
  """
  def index_changed do
    stale =
      from(d in Document.Document,
        left_join: s in SearchDocument,
        on: s.document_id == d.id,
        where: is_nil(s.id) or s.indexed_at < d.updated_at,
        select: d.id
      )
      |> Repo.all()

    deleted =
      from(s in SearchDocument,
        left_join: d in Document.Document,
        on: d.id == s.document_id,
        where: is_nil(d.id),
        select: s.document_id
      )
      |> Repo.all()

    (stale ++ deleted)
    |> Enum.chunk_every(@chunk_size)
    |> Enum.reduce_while({:ok, 0}, fn ids, {:ok, count} ->
      case index_documents(ids) do
        :ok -> {:cont, {:ok, count + length(ids)}}
        error -> {:halt, error}
      end
    end)
  end

  # Their rows in search_documents, kept if they were there, then their
  # stems: a statement each, a round trip on libSQL.
  defp add([]), do: :ok

  defp add(documents) do
    {_count, rows} =
      Repo.insert_all(
        SearchDocument,
        for {document, text, _, _} <- documents do
          %{document_id: document.id, text: text, indexed_at: document.updated_at}
        end,
        on_conflict: {:replace, [:text, :indexed_at]},
        conflict_target: [:document_id],
        returning: [:id, :document_id]
      )

    row_ids = Map.new(rows, &{&1.document_id, &1.id})

    Repo.query!(
      "INSERT INTO search_index(rowid, title, body) SELECT value ->> 0, value ->> 1, value ->> 2 FROM json_each(?)",
      [Jason.encode!(for {d, _, title, body} <- documents, do: [row_ids[d.id], title, body])]
    )
  end

  defp stems(text), do: text |> analyze() |> Enum.join(" ")

  ## The analysis

  @doc """
  The stems of the words of `text`, in their order, as indexed: words are
  letters and digits, lowercased, reduced to their stem by the French
  Snowball stemmer, then stripped of their accents; those over 40 bytes are
  dropped. The stemmer is that of Tantivy, which indexed before: the same
  stems.
  """
  def analyze(text) do
    words =
      for [word] <- Regex.scan(~r/[\p{L}\p{N}]+/u, text),
          word = String.downcase(word),
          byte_size(word) <= @max_word_bytes,
          do: word

    # each word stemmed once: a body repeats most of its words
    stems = words |> Enum.uniq() |> Map.new(&{&1, stem(&1)})

    for word <- words, do: stems[word]
  end

  @doc "The stem of a lowercase `word` (see `analyze/1`)."
  def stem(word), do: word |> Text.Stemmer.stem(:fr) |> fold()

  defp fold(word) do
    if ascii?(word) do
      word
    else
      word
      |> String.replace(["œ", "æ", "ß"], fn
        "œ" -> "oe"
        "æ" -> "ae"
        "ß" -> "ss"
      end)
      |> :unicode.characters_to_nfd_binary()
      |> String.replace(~r/\p{Mn}/u, "")
    end
  end

  defp ascii?(<<>>), do: true
  defp ascii?(<<c, rest::binary>>) when c < 128, do: ascii?(rest)
  defp ascii?(_), do: false
end
