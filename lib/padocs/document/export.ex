defmodule Padocs.Document.Export do
  @moduledoc """
  Rendering a document's Yjs snapshot into plain text, Markdown, Typst markup,
  and compiled PDF, plus sanitising its export filename.
  """
  use Gettext, backend: PadocsWeb.Gettext

  alias Padocs.Document.{Body, Document}

  @doc "The body of a document as Markdown, from its saved snapshot."
  def markdown(%Document{snapshot: snapshot}), do: body(snapshot, :markdown)

  @doc """
  A document as a Typst file, its title above its body, from its saved
  snapshot (see `YexBlockNote.to_typst/2`), in the language `lang` (`"fr"`
  or `"en"`): its hyphenation and quotes, the names of its files.
  """
  def typst(%Document{snapshot: snapshot, title: title}, lang \\ "fr"),
    do: body(snapshot, {:typst, title: title, lang: lang})

  @doc """
  The name of a file exported from a document, without extension: its title
  without the characters file systems refuse, nor runs of spaces.
  """
  def export_filename(%{title: title}) do
    case title && title |> String.replace(~r{[/\\:*?"<>|\x00-\x1f\s]+}, " ") |> String.trim() do
      blank when blank in [nil, ""] -> gettext("Untitled")
      name -> String.slice(name, 0, 120)
    end
  end

  @doc """
  A document as a PDF, compiled from `typst/2` in `lang`: `{:ok, pdf}`, or
  `{:error, reason}`.
  """
  def pdf(%Document{} = document, lang \\ "fr") do
    # Typst.render_to_pdf/3 runs its markup through EEx first: a `<%` written
    # in a document must stay text, not become Elixir code.
    markup = document |> typst(lang) |> String.replace("<%", "<%%")

    # Typst can read the files under its root directory: an empty one.
    root = Path.join(System.tmp_dir!(), "padocs-typst-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    try do
      Typst.render_to_pdf(markup, [], root_dir: root)
    after
      File.rm_rf(root)
    end
  end

  @doc """
  Extracts the body of a Yjs snapshot as `:markdown`, `:text`, or
  `{:typst, opts}`. While the document is being edited, it can miss the
  changes of the last seconds (see `Padocs.Document.YPersistence`).
  """
  def body(snapshot, format) do
    doc = Yex.Doc.new()
    if snapshot, do: Yex.apply_update(doc, snapshot)

    case format do
      :markdown -> Body.to_markdown(doc)
      :text -> Body.text(doc)
      {:typst, opts} -> Body.to_typst(doc, opts)
    end
  end
end
