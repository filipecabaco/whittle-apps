defmodule WhittleMicro.Server do
  @moduledoc """
  Serves micro apps at http://127.0.0.1:4749 for the browser on this Mac.

  Anyone on this Mac can reach the port, and any web page can send requests to
  it, so: it listens on 127.0.0.1 only, answers only a Host of 127.0.0.1 or
  localhost on its port (which stops DNS rebinding), turns away a request whose
  Origin is another site, and runs nothing without the key it made when it
  started, which only its own pages carry.
  """

  use Plug.Router

  alias WhittleMicro.{Apps, Page}

  @port 4749

  def port, do: @port

  plug(:guard)
  plug(:match)
  plug(Plug.Parsers, parsers: [:json], json_decoder: JSON, length: 300_000)
  plug(:dispatch)

  @doc "Starts serving. It stops after `idle` minutes with no requests (nil: never)."
  def start(port \\ @port, idle \\ 60) do
    prepare(port)

    with {:ok, pid} <- Bandit.start_link(plug: __MODULE__, ip: {127, 0, 0, 1}, port: port, startup_log: false) do
      if idle, do: spawn_link(fn -> watch(idle * 60_000) end)
      {:ok, pid}
    end
  end

  @doc "Makes a new key, for this run only, and notes the port. Returns the key."
  def prepare(port) do
    key = Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)
    :persistent_term.put({__MODULE__, :key}, key)
    :persistent_term.put({__MODULE__, :port}, port)
    :persistent_term.put({__MODULE__, :touched}, :atomics.new(1, signed: true))
    touch()
    key
  end

  @doc "Whether a whittle-micro is already serving on the port."
  def serving?(port \\ @port) do
    case :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false], 1_000) do
      {:ok, socket} ->
        :gen_tcp.send(socket, "GET /health HTTP/1.1\r\nHost: 127.0.0.1:#{port}\r\nConnection: close\r\n\r\n")
        reply = receive_all(socket, "")
        :gen_tcp.close(socket)
        reply =~ "whittle-micro"

      _ ->
        false
    end
  end

  defp receive_all(socket, acc) do
    case :gen_tcp.recv(socket, 0, 1_000) do
      {:ok, data} -> receive_all(socket, acc <> data)
      _ -> acc
    end
  end

  get "/health" do
    send_resp(conn, 200, "whittle-micro")
  end

  get "/" do
    html(conn, Page.index(Apps.list()))
  end

  get "/kit" do
    html(conn, Page.gallery())
  end

  # The kit is part of the binary; nothing on a page comes from anywhere else.
  get "/kit.css" do
    conn |> put_resp_content_type("text/css") |> put_resp_header("cache-control", "no-cache") |> send_resp(200, Page.css())
  end

  get "/kit.js" do
    conn |> put_resp_content_type("text/javascript") |> put_resp_header("cache-control", "no-cache") |> send_resp(200, Page.js())
  end

  get "/a/:name" do
    case Apps.get(name) do
      {:ok, app} -> html(conn, Page.app(app, key()))
      {:error, why} -> html(conn, 404, Page.missing(why))
    end
  end

  post "/a/:name/run" do
    with :ok <- keyed(conn), {:ok, app} <- Apps.get(name) do
      case Apps.run(app, conn.body_params) do
        {:ok, result} -> json(conn, 200, result)
        {:error, why} -> json(conn, 422, %{"status" => "error", "why" => why})
      end
    else
      {:error, why} -> json(conn, 403, %{"status" => "error", "why" => why})
    end
  end

  match _ do
    send_resp(conn, 404, "Not here.")
  end

  # Before anything else: only this Mac's own pages, at this address.
  defp guard(conn, _) do
    touch()
    port = :persistent_term.get({__MODULE__, :port}, @port)
    here = ["http://127.0.0.1:#{port}", "http://localhost:#{port}"]

    cond do
      conn.host not in ["127.0.0.1", "localhost"] or conn.port != port ->
        conn |> send_resp(403, "Not allowed.") |> halt()

      (origin = conn |> get_req_header("origin") |> List.first()) && origin not in here ->
        conn |> send_resp(403, "Not allowed.") |> halt()

      true ->
        conn
        |> put_resp_header("x-frame-options", "DENY")
        |> put_resp_header("referrer-policy", "no-referrer")
        |> put_resp_header(
          "content-security-policy",
          "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'"
        )
    end
  end

  defp keyed(conn) do
    given = conn |> get_req_header("x-micro-key") |> List.first()

    if is_binary(given) and Plug.Crypto.secure_compare(given, key()),
      do: :ok,
      else: {:error, "This page is from an older whittle-micro. Reload it."}
  end

  defp key, do: :persistent_term.get({__MODULE__, :key})

  defp html(conn, status \\ 200, body), do: conn |> put_resp_content_type("text/html") |> send_resp(status, body)
  defp json(conn, status, body), do: conn |> put_resp_content_type("application/json") |> send_resp(status, JSON.encode!(body))

  # When it was last asked anything, for stopping once it's unused.
  defp touch do
    if touched = :persistent_term.get({__MODULE__, :touched}, nil), do: :atomics.put(touched, 1, System.monotonic_time(:millisecond))
  end

  defp watch(idle) do
    Process.sleep(min(idle, 60_000))
    unused = System.monotonic_time(:millisecond) - :atomics.get(:persistent_term.get({__MODULE__, :touched}), 1)
    if unused >= idle, do: System.stop(0), else: watch(idle)
  end
end
