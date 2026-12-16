defmodule PadocsWeb.FileControllerTest do
  use PadocsWeb.ConnCase

  alias Padocs.{Document, Files, Fixtures}

  @png Fixtures.image("plain.png")

  setup %{conn: conn} do
    owner = Fixtures.confirmed_user()
    document = Fixtures.create_document!(owner, %{title: "Notes"})
    %{conn: Fixtures.log_in(conn, owner), owner: owner, document: document}
  end

  defp upload(conn, path, data) do
    conn
    |> put_req_header("content-type", "application/octet-stream")
    |> post(path, data)
  end

  test "an image uploaded into a document is read back", %{conn: conn, document: document} do
    conn = upload(conn, ~p"/documents/#{document.id}/files", @png)
    assert %{"id" => id, "url" => url} = json_response(conn, 201)
    assert url == "/files/#{id}"

    conn = get(recycle(conn), url)
    assert response(conn, 200) == @png
    assert response_content_type(conn, :png) =~ "image/png"
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert ["private" <> _] = get_resp_header(conn, "cache-control")
  end

  test "an image of an import, without document", %{conn: conn, owner: owner} do
    conn = upload(conn, ~p"/files", @png)
    assert %{"id" => id} = json_response(conn, 201)
    assert {:ok, %{document_id: nil}} = Files.get_readable(owner, id)
  end

  test "not signed in, nothing is uploaded", %{document: document} do
    conn = upload(build_conn(), ~p"/documents/#{document.id}/files", @png)
    assert json_response(conn, 401)
  end

  test "a document the user cannot write", %{document: document} do
    conn =
      build_conn()
      |> Fixtures.log_in(Fixtures.confirmed_user())
      |> upload(~p"/documents/#{document.id}/files", @png)

    assert %{"error" => "forbidden"} = json_response(conn, 403)
  end

  test "not an image, or too large", %{conn: conn, document: document} do
    path = ~p"/documents/#{document.id}/files"

    assert %{"error" => "unsupported_type"} =
             conn |> upload(path, "<svg></svg>") |> json_response(415)

    big = @png <> :binary.copy("x", Files.max_bytes())

    assert %{"error" => "too_large"} =
             conn |> upload(path, big) |> json_response(413)
  end

  test "a file is not found by who cannot read its document", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, file} = Files.upload(owner, document.id, @png)

    stranger = build_conn() |> Fixtures.log_in(Fixtures.confirmed_user())
    assert stranger |> get(~p"/files/#{file.id}") |> response(404)
    assert build_conn() |> get(~p"/files/#{file.id}") |> response(404)
    assert conn |> get(~p"/files/#{Ecto.UUID.generate()}") |> response(404)
  end

  test "anyone reads it while the document has a public link", %{
    owner: owner,
    document: document
  } do
    {:ok, file} = Files.upload(owner, document.id, @png)
    {:ok, _token} = Document.enable_public_link(owner, document.id)

    conn = build_conn() |> get(~p"/files/#{file.id}")
    assert response(conn, 200) == @png
    assert [etag] = get_resp_header(conn, "etag")
    assert get_resp_header(conn, "cache-control") == ["private, max-age=86400, immutable"]

    not_modified =
      build_conn()
      |> put_req_header("if-none-match", etag)
      |> get(~p"/files/#{file.id}")

    assert response(not_modified, 304) == ""

    list_match =
      build_conn()
      |> put_req_header("if-none-match", ~s("other", #{etag}))
      |> get(~p"/files/#{file.id}")

    assert response(list_match, 304) == ""

    wildcard_match =
      build_conn()
      |> put_req_header("if-none-match", "*")
      |> get(~p"/files/#{file.id}")

    assert response(wildcard_match, 304) == ""

    quoted_comma_star =
      build_conn()
      |> put_req_header("if-none-match", ~s("a,*,b"))
      |> get(~p"/files/#{file.id}")

    assert response(quoted_comma_star, 200) == @png
  end

  test "returns 503 when a local file is missing on disk", %{
    conn: conn,
    owner: owner,
    document: document
  } do
    {:ok, file} = Files.upload(owner, document.id, @png)
    {:path, path} = Files.serve(file)
    File.rm!(path)

    assert conn |> get(~p"/files/#{file.id}") |> response(503)

    assert conn
           |> put_req_header("if-none-match", ~s("#{file.id}"))
           |> get(~p"/files/#{file.id}")
           |> response(503)
  end

  describe "from a Bunny Storage zone" do
    setup do
      previous = Application.fetch_env!(:padocs, Padocs.Files.Store)

      Application.put_env(:padocs, Padocs.Files.Store,
        storage:
          {Padocs.Files.BunnyStorage,
           zone: "zone", access_key: "key", req_options: [plug: {Req.Test, __MODULE__}]}
      )

      on_exit(fn -> Application.put_env(:padocs, Padocs.Files.Store, previous) end)
    end

    test "the application reads and sends the bytes", %{conn: conn, document: document} do
      Req.Test.stub(__MODULE__, fn conn ->
        case conn.method do
          "PUT" -> Plug.Conn.send_resp(conn, 201, "")
          "GET" -> Plug.Conn.send_resp(conn, 200, @png)
        end
      end)

      conn = upload(conn, ~p"/documents/#{document.id}/files", @png)
      assert %{"url" => url} = json_response(conn, 201)

      conn = get(recycle(conn), url)
      assert response(conn, 200) == @png
      assert response_content_type(conn, :png) =~ "image/png"
      assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    end

    test "a zone that does not answer", %{conn: conn, owner: owner, document: document} do
      Req.Test.stub(__MODULE__, fn conn ->
        case conn.method do
          "PUT" -> Plug.Conn.send_resp(conn, 201, "")
          "GET" -> Plug.Conn.send_resp(conn, 403, "")
        end
      end)

      {:ok, file} = Files.upload(owner, document.id, @png)
      assert conn |> get(~p"/files/#{file.id}") |> response(503)
    end

    @tag :capture_log
    test "a file the zone refuses is not kept", %{conn: conn, document: document} do
      Req.Test.stub(__MODULE__, &Plug.Conn.send_resp(&1, 401, ""))

      conn = upload(conn, ~p"/documents/#{document.id}/files", @png)
      assert %{"error" => "storage"} = json_response(conn, 503)
      assert Files.list_ids([document.id]) == []
    end
  end

  describe "copy of an image on another site" do
    setup do
      # the site of the tests is on the loopback, which the guard refuses
      Application.put_env(:padocs, Padocs.Files.Fetch,
        allowed_address?: &(&1 == {127, 0, 0, 1} or Padocs.Files.Fetch.public_address?(&1))
      )

      on_exit(fn -> Application.delete_env(:padocs, Padocs.Files.Fetch) end)
      %{site: Padocs.ImageSite.start()}
    end

    defp copy(conn, url) do
      conn
      |> put_req_header("content-type", "text/plain; charset=utf-8")
      |> post(~p"/files/copy", url)
    end

    test "is stored for the import, without document", %{conn: conn, owner: owner, site: site} do
      assert %{"id" => id, "url" => url} = conn |> copy("#{site}/plain.png") |> json_response(201)
      assert url == "/files/#{id}"
      assert {:ok, %{document_id: nil} = file} = Files.get_readable(owner, id)
      assert Files.read(file) == {:ok, @png}
    end

    test "only an image", %{conn: conn, site: site} do
      assert %{"error" => "unsupported_type"} =
               conn |> copy("#{site}/page.html") |> json_response(415)
    end

    test "never from an internal address", %{conn: conn} do
      for url <- ["http://169.254.169.254/latest/meta-data/", "http://10.0.0.1/a.png"] do
        assert %{"error" => "forbidden_address"} =
                 conn |> copy(url) |> json_response(422)
      end

      assert %{"error" => "invalid_url"} =
               conn |> copy("file:///etc/passwd") |> json_response(422)
    end

    test "a site that fails", %{conn: conn, site: site} do
      assert %{"error" => "http_404"} = conn |> copy("#{site}/missing") |> json_response(502)
    end

    test "not signed in", %{site: site} do
      assert build_conn() |> copy("#{site}/plain.png") |> json_response(401)
    end

    test "refuses before downloading when the pending quota is already full", %{
      conn: conn,
      owner: owner,
      site: site
    } do
      {:ok, file} = Files.upload(owner, nil, @png)

      file
      |> Ecto.Changeset.change(size: Files.max_pending_bytes())
      |> Padocs.SqliteRepo.update!()

      # Even against an unreachable/missing endpoint, the quota check fires first.
      assert %{"error" => "too_many_pending"} =
               conn |> copy("#{site}/missing") |> json_response(429)
    end
  end
end
