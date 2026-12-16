defmodule Padocs.ImageSite do
  @moduledoc """
  A site serving images for the tests of `PadocsWeb.FileController`, on the
  loopback (see `start/0`): `/plain.png`, a redirect (`/redirect?to=…`),
  endless redirects (`/loop`), a
  body too large (`/large`), a slow reply (`/slow`), a missing page
  (`/missing`), a page (`/page.html`).
  """
  @behaviour Plug

  import Plug.Conn

  @doc "Starts it on a free port of the loopback, under the test: its base URL."
  def start do
    pid =
      ExUnit.Callbacks.start_supervised!(
        {Bandit, plug: __MODULE__, scheme: :http, ip: :loopback, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    "http://127.0.0.1:#{port}"
  end

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%{request_path: "/plain.png"} = conn, _opts),
    do:
      conn
      |> put_resp_content_type("image/png")
      |> send_resp(200, Padocs.Fixtures.image("plain.png"))

  def call(%{request_path: "/redirect"} = conn, _opts) do
    conn = fetch_query_params(conn)
    conn |> put_resp_header("location", conn.query_params["to"]) |> send_resp(302, "")
  end

  def call(%{request_path: "/loop"} = conn, _opts),
    do: conn |> put_resp_header("location", "/loop") |> send_resp(302, "")

  def call(%{request_path: "/large"} = conn, _opts) do
    conn = send_chunked(conn, 200)

    Enum.reduce_while(1..100, conn, fn _, conn ->
      case chunk(conn, :binary.copy("x", 10_000)) do
        {:ok, conn} -> {:cont, conn}
        {:error, _} -> {:halt, conn}
      end
    end)
  end

  def call(%{request_path: "/slow"} = conn, _opts) do
    receive do
    after
      1_000 -> send_resp(conn, 200, "late")
    end
  end

  def call(%{request_path: "/page.html"} = conn, _opts),
    do: conn |> put_resp_content_type("text/html") |> send_resp(200, "<p>not an image</p>")

  def call(conn, _opts), do: send_resp(conn, 404, "")
end
