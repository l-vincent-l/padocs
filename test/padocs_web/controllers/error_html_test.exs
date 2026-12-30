defmodule PadocsWeb.ErrorHTMLTest do
  use ExUnit.Case, async: true

  # Bring render_to_string/4 for testing custom views
  import Phoenix.Template, only: [render_to_string: 4]

  test "renders 404.html" do
    html = render_to_string(PadocsWeb.ErrorHTML, "404", "html", [])
    assert html =~ "404"
    # the bar of the other pages, its mark leading to the documents
    assert html =~ ~s(id="documents-link")
    assert html =~ ~s(href="/documents")
  end

  test "renders 500.html" do
    html = render_to_string(PadocsWeb.ErrorHTML, "500", "html", [])
    assert html =~ "500"
    # the bar of the other pages, its mark leading to the documents
    assert html =~ ~s(id="documents-link")
    assert html =~ ~s(href="/documents")
  end
end
