defmodule Padocs.Document.Snippet do
  @moduledoc """
  Fragment of a text around the words of a search query, these words marked,
  to show where a document matches.

  The words marked are those the search found: their stem (see
  `Padocs.Document.Search.analyze/1`) is one of the query, or starts with
  the stem of its last word. Stemming each word of a long body would cost
  more than the search itself: a regular expression first finds the words
  that start like a stem of the query, whatever their accents and case, and
  only those are stemmed. The fragment is the one of `@length` bytes or so
  holding the most different words of the query, the first such one.
  """
  alias Padocs.Document.Search

  @typedoc "A part of the fragment: plain text, or a word of the query."
  @type segment :: {:text | :match, String.t()}

  @typedoc "The stems of a query: whole words, or the start of words."
  @type terms :: [{String.t(), :word | :prefix}]

  # The fragment's length, in bytes, and how much of it before its first word
  @length 200
  @lead 40
  @max_word_bytes 40
  # The words a fragment may start at
  @anchors 100

  @accents %{
    "a" => "aàâäáãå",
    "c" => "cç",
    "e" => "eéèêë",
    "i" => "iîïíì",
    "n" => "nñ",
    "o" => "oôöóòõø",
    "u" => "uùûüú",
    "y" => "yÿý"
  }

  @doc """
  The segments of the fragment of `text` matching `terms`. "…" marks where
  `text` is cut, and line breaks become spaces. `nil` when no word matches.
  """
  @spec segments(String.t() | nil, terms()) :: [segment()] | nil
  def segments(nil, _terms), do: nil
  def segments(_text, []), do: nil

  def segments(text, terms) do
    case matches(text, terms) do
      [] -> nil
      matches -> text |> fragment(matches) |> to_segments(text)
    end
  end

  # The `{start, length, stem}` of the words of `text` matching `terms`.
  defp matches(text, terms) do
    words = for {stem, :word} <- terms, into: MapSet.new(), do: stem
    prefixes = for {stem, :prefix} <- terms, do: stem

    text
    |> then(&Regex.scan(candidates(terms), &1, return: :index))
    |> Enum.map(fn [{start, length}] -> {start, length} end)
    |> Enum.reject(fn {_start, length} -> length > @max_word_bytes end)
    |> Enum.map_reduce(%{}, fn {start, length}, stems ->
      word = String.downcase(binary_part(text, start, length))
      stems = Map.put_new_lazy(stems, word, fn -> Search.stem(word) end)
      {{start, length, stems[word]}, stems}
    end)
    |> elem(0)
    |> Enum.filter(fn {_start, _length, stem} ->
      MapSet.member?(words, stem) or Enum.any?(prefixes, &String.starts_with?(stem, &1))
    end)
  end

  # The words starting like a stem of `terms`, accents aside: all but the
  # last two letters of the stem, at least three, as a stem may end
  # otherwise than its words ("cheval", "chevaux").
  defp candidates(terms) do
    starts =
      terms
      |> Enum.map(fn {stem, _kind} ->
        stem |> String.slice(0, max(String.length(stem) - 2, 3)) |> pattern()
      end)
      |> Enum.uniq()
      |> Enum.join("|")

    Regex.compile!("(?<![\\p{L}\\p{N}])(?:#{starts})[\\p{L}\\p{N}]*", "iu")
  end

  # "oe" and "ae" also as the ligatures they were folded from
  defp pattern(start) do
    start
    |> String.split(~r/oe|ae/, include_captures: true)
    |> Enum.map_join(fn
      "oe" -> "(?:oe|œ)"
      "ae" -> "(?:ae|æ)"
      part -> for <<char::utf8 <- part>>, into: "", do: accents(<<char::utf8>>)
    end)
  end

  defp accents(char) do
    case @accents do
      %{^char => chars} -> "[#{chars}]"
      _ -> Regex.escape(char)
    end
  end

  # The fragment holding the most different stems, the first such one:
  # `{from, to, matches}`, byte positions in the text.
  defp fragment(text, matches) do
    {from, min_end, _count} =
      matches
      # enough to choose from, in a body that repeats them
      |> Enum.take(@anchors)
      |> Enum.with_index()
      |> Enum.map(fn {{start, length, _stem}, i} ->
        count =
          matches
          |> Enum.drop(i)
          |> Enum.take_while(fn {s, l, _} -> s + l <= start + @length - @lead end)
          |> Enum.uniq_by(&elem(&1, 2))
          |> length()

        {start, start + length, count}
      end)
      |> Enum.max_by(&elem(&1, 2))
      |> then(fn {start, anchor_end, count} -> {cut_start(text, start), anchor_end, count} end)

    to = cut_end(text, from, min_end)
    {from, to, for({s, l, _} <- matches, s >= from and s + l <= to, do: {s, l})}
  end

  # A little before the first word, after a space: whole words only. Spaces
  # are ASCII, never inside a character.
  defp cut_start(_text, start) when start <= @lead, do: 0

  defp cut_start(text, start) do
    case :binary.match(binary_part(text, start - @lead, @lead), [" ", "\n", "\t"]) do
      {position, 1} -> start - @lead + position + 1
      :nomatch -> start
    end
  end

  defp cut_end(text, from, _min_end) when from + @length >= byte_size(text), do: byte_size(text)

  defp cut_end(text, from, min_end) do
    # Only cut after the anchor word: a long unspaced token right after it must
    # not pull `to` before `min_end` and drop the match.
    spaces =
      binary_part(text, from, @length)
      |> :binary.matches([" ", "\n", "\t"])
      |> Enum.filter(fn {pos, _} -> from + pos >= min_end end)

    case spaces do
      [] ->
        # Keep the anchor word intact, and only extend to the next space if it
        # stays within a bounded tail window (so a huge unspaced token after
        # the match cannot bloat the snippet).
        limit = min(max(from + @length, min_end), byte_size(text))
        bounded_next_space(text, limit, min_end)

      spaces ->
        from + (spaces |> List.last() |> elem(0))
    end
  end

  defp bounded_next_space(text, limit, min_end) do
    remaining = byte_size(text) - limit

    if remaining <= @max_word_bytes do
      case :binary.match(binary_part(text, limit, remaining), [" ", "\n", "\t"]) do
        {position, 1} -> limit + position
        :nomatch -> byte_size(text)
      end
    else
      case :binary.match(binary_part(text, limit, @max_word_bytes), [" ", "\n", "\t"]) do
        {position, 1} -> limit + position
        :nomatch -> min_end
      end
    end
  end

  defp to_segments({from, to, matches}, text) do
    {segments, position} =
      Enum.flat_map_reduce(matches, from, fn {start, length}, position ->
        {[
           {:text, binary_part(text, position, start - position)},
           {:match, binary_part(text, start, length)}
         ], start + length}
      end)

    ([{:text, if(from > 0, do: "…", else: "")} | segments] ++
       [
         {:text, binary_part(text, position, to - position)},
         {:text, if(to < byte_size(text), do: "…", else: "")}
       ])
    |> Enum.map(fn
      {:text, text} -> {:text, String.replace(text, ~r/\s+/u, " ")}
      match -> match
    end)
    |> Enum.chunk_by(&elem(&1, 0))
    |> Enum.flat_map(fn
      [{:text, _} | _] = texts -> [{:text, Enum.map_join(texts, &elem(&1, 1))}]
      matches -> matches
    end)
    |> Enum.reject(&(&1 == {:text, ""}))
  end
end
