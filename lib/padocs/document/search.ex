defmodule Padocs.Document.Search do
  @moduledoc """
  Full-text search in the documents' titles and bodies, with SQLite's FTS5.

  The index is in the database, next to the documents (see the migration
  `AddSearchIndex`): `Padocs.Document.SearchIndex` indexes again the
  documents that changed (`index_documents/1`). The accesses and the tags
  are read from their tables, so that the index needs no change when they
  do. The text of each body is kept beside the index, to cut the snippets of
  the results from it.

  A search (`search/4`) takes the best matches first, then keeps those the
  user can read, walking up their ancestors: listing all the documents they
  can read would cost more, past some thousands (130 ms at 20,000). When
  too few of these candidates are readable, and there were more, it
  searches again among the ids of the documents the user can read.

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

  alias Padocs.Document
  alias Padocs.Document.{SearchDocument, Snippet}
  alias Padocs.SqliteRepo, as: Repo

  @limit 20
  # The best matches whose accesses are checked one by one (see search/4)
  @candidates 200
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
  carrying that tag.

  `:candidates`: how many of the best matches to check the accesses of
  before searching among the readable documents (#{@candidates}).
  """
  def search(query, user, tag_id \\ nil, opts \\ []) do
    with {:ok, terms, match} <- parse(query) do
      candidate_count = Keyword.get(opts, :candidates, @candidates)
      candidates = best(match, tag_id, candidate_count)
      documents = readable(candidates, user)

      # Fewer than 20 readable among as many candidates as asked for: more
      # matches may follow, readable ones among them. Otherwise these are
      # the best readable ones, as a readable document further down ranks
      # lower, or all of them, every match having been seen.
      documents =
        if length(documents) < @limit and length(candidates) == candidate_count,
          do: match |> readable_best(user, tag_id) |> readable(user),
          else: documents

      texts = texts(Enum.map(documents, & &1.id))
      Enum.map(documents, &%{&1 | snippet: Snippet.segments(texts[&1.id], terms)})
    else
      :none -> []
    end
  end

  # The ids of the best `count` matches, best first.
  defp best(match, tag_id, count) do
    match
    |> matching(tag_id)
    |> limit(^count)
    |> Repo.all()
  end

  # The ids of the best matches among the documents `user` can read.
  defp readable_best(match, user, tag_id) do
    match
    |> matching(tag_id)
    |> where([s], s.document_id in subquery(Document.readable_ids_query(user)))
    |> limit(@limit)
    |> Repo.all()
  end

  defp matching(match, tag_id) do
    from(s in SearchDocument,
      join: i in "search_index",
      on: i.rowid == s.id,
      where: fragment("? MATCH ?", i.search_index, ^match),
      order_by: i.rank,
      select: s.document_id
    )
    |> tagged(tag_id)
  end

  # The first 20 documents of `ids` that `user` can read, in their order.
  defp readable([], _user), do: []

  defp readable(ids, user) do
    documents = user |> Document.list_documents(ids) |> Map.new(&{&1.id, &1})
    ids |> Enum.map(&documents[&1]) |> Enum.reject(&is_nil/1) |> Enum.take(@limit)
  end

  defp texts(ids) do
    from(s in SearchDocument, where: s.document_id in ^ids, select: {s.document_id, s.text})
    |> Repo.all()
    |> Map.new()
  end

  defp tagged(query, nil), do: query

  defp tagged(query, tag_id) do
    tagged = from t in "documents_tags", where: t.tag_id == ^tag_id, select: t.document_id
    where(query, [s], s.document_id in subquery(tagged))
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

        match =
          Enum.join(phrases ++ prefix_match(prefix), " OR ") <>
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
  def index_documents(ids) do
    # analyzed before the transaction, which holds the database's lock
    documents =
      for {document, text, _tags} <- Document.list_documents_with_text(ids) do
        {document, text, stems(document.title || ""), stems(text)}
      end

    found = for {document, _, _, _} <- documents, do: document.id

    Repo.transact(fn ->
      # the stems of the indexed documents, then the rows of those deleted
      Repo.query!(
        "DELETE FROM search_index WHERE rowid IN (SELECT id FROM search_documents WHERE document_id IN (SELECT value FROM json_each(?)))",
        [Jason.encode!(ids)]
      )

      Repo.delete_all(from s in SearchDocument, where: s.document_id in ^(ids -- found))
      add(documents)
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
    words = for [word] <- Regex.scan(~r/[\p{L}\p{N}]+/u, text), do: String.downcase(word)

    # each word stemmed once: a body repeats most of its words
    stems = words |> Enum.uniq() |> Map.new(&{&1, stem(&1)})

    for word <- words, byte_size(word) <= @max_word_bytes, do: stems[word]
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
