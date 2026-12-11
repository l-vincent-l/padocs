defmodule Padocs.Document.SnippetTest do
  use ExUnit.Case, async: true

  alias Padocs.Document.{Search, Snippet}

  test "is nil when no word matches" do
    assert Snippet.segments("rien ici", [{"chat", :word}]) == nil
    assert Snippet.segments(nil, [{"chat", :word}]) == nil
  end

  test "marks the words of the query, whatever their form, accents and case" do
    terms = [{Search.stem("chat"), :word}, {Search.stem("cafe"), :word}]

    assert Snippet.segments("Le café et les Chats", terms) ==
             [text: "Le ", match: "café", text: " et les ", match: "Chats"]
  end

  test "marks the words of a stem that is not their start" do
    assert Snippet.segments("Des chevaux", [{"cheval", :word}]) ==
             [text: "Des ", match: "chevaux"]
  end

  test "marks the words the last word of the query starts, only those" do
    assert Snippet.segments("L'association et l'assiette", [{"associ", :prefix}]) ==
             [text: "L'", match: "association", text: " et l'assiette"]
  end

  test "does not mark the words only starting like a whole word of the query" do
    assert Snippet.segments("Un article", [{"art", :word}]) == nil
  end

  test "cuts the text around the words, and turns line breaks into spaces" do
    filler = String.duplicate("bla ", 60)
    text = filler <> "Le chat dort.\nPuis le chien arrive. " <> filler

    assert [
             {:text, "…" <> _},
             {:match, "chat"},
             {:text, " dort. Puis le "},
             {:match, "chien"} | rest
           ] =
             Snippet.segments(text, [{"chat", :word}, {"chien", :word}])

    assert {:text, last} = List.last(rest)
    assert String.ends_with?(last, "…")
  end

  test "chooses the fragment holding the most different words" do
    text = "Le chat. " <> String.duplicate("bla ", 100) <> "Le chat et le chien."

    assert [{:text, "…" <> _}, {:match, "chat"}, {:text, " et le "}, {:match, "chien"}, _] =
             Snippet.segments(text, [{"chat", :word}, {"chien", :word}])
  end

  test "keeps the matched word and bounds length when followed by a long unspaced token" do
    text = "Avant le mot chat/" <> String.duplicate("x", 10_000) <> " fin"
    segments = Snippet.segments(text, [{"chat", :word}])

    assert {:match, "chat"} in segments
    total_bytes = Enum.reduce(segments, 0, fn {_, s}, acc -> acc + byte_size(s) end)
    assert total_bytes < 250
  end
end
