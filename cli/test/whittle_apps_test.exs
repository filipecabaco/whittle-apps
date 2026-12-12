defmodule WhittleAppsTest do
  # One home and one fake whittle for every test, so they don't run at once.
  use ExUnit.Case, async: false
  import Plug.Test
  import Plug.Conn

  alias WhittleApps.{Apps, Server}

  @models [
    %{"name" => "docker", "kind" => "cli", "draft" => nil},
    %{"name" => "emoji", "kind" => "text", "draft" => nil},
    %{"name" => "leak-guard", "kind" => "tool", "draft" => nil},
    %{"name" => "repo-stats", "kind" => "chain", "draft" => nil},
    %{"name" => "half", "kind" => "text", "draft" => true}
  ]

  setup do
    home = Path.join(System.tmp_dir!(), "whittle-apps-#{System.unique_integer([:positive])}")
    System.put_env("WHITTLE_MICRO_HOME", home)
    test = self()

    # What whittle would print, and each call it got, with what it could read.
    Application.put_env(:whittle_apps, :exec, fn args, folder ->
      # Only a folder the app made for pasted text; whittle's own is left alone.
      files =
        if String.starts_with?(folder, Apps.home()),
          do: folder |> File.ls!() |> Map.new(&{&1, File.read!(Path.join(folder, &1))}),
          else: %{}

      send(test, {:whittle, args, files})
      reply(args)
    end)

    on_exit(fn ->
      File.rm_rf!(home)
      System.delete_env("WHITTLE_MICRO_HOME")
      Application.delete_env(:whittle_apps, :exec)
    end)

    :ok
  end

  defp reply(["list", "--json"]), do: {JSON.encode!(@models), 0}
  defp reply(["run", "--why", "--json", "--", "which docker containers are running"]), do: {~s({"model":"docker","why":"plainly"}), 0}
  defp reply(["run", "--why", "--json", "--", "an emoji for a word"]), do: {~s({"model":"emoji","why":"rules"}), 0}
  defp reply(["run", "--why", "--json", "--", "hide private things"]), do: {~s({"model":"leak-guard","why":"rules"}), 0}

  defp reply(["run", "--why", "--json", "--", "write me a poem"]),
    do: {~s({"model":null,"why":"No small model does that.","needs":"large"}), 0}

  defp reply(["run", "--json" | _]), do: {"1. a step on stderr\n" <> ~s({"model":"m","answer":"ok"}), 0}
  defp reply(_), do: {"Try: whittle help", 1}

  # Makes an app, then forgets the calls making it took, so a test sees only its own.
  defp made(request, opts \\ []) do
    made = Apps.make(request, opts)
    flush()
    made
  end

  defp flush do
    receive do
      {:whittle, _, _} -> flush()
    after
      0 -> :ok
    end
  end

  describe "make" do
    test "a model that runs commands is a board, named from the request" do
      assert {:ok, app} = Apps.make("which docker containers are running")
      assert %{"name" => "docker-containers-running", "block" => "board", "model" => "docker", "every" => 30} = app
      assert {:ok, ^app} = Apps.get("docker-containers-running")
    end

    test "a text model is a field to type in, and a tool a box to paste in" do
      assert {:ok, %{"block" => "ask", "every" => nil}} = Apps.make("an emoji for a word")
      assert {:ok, %{"block" => "paste"}} = Apps.make("hide private things")
    end

    test "with no small model for it and no large model to ask, nothing is made, and it says what to do" do
      assert {:error, why} = Apps.make("write me a poem")
      assert why =~ "No small model takes that"
      assert why =~ "whittle large add"
      assert Apps.list() == []
    end

    test "a name is checked, and an app isn't replaced" do
      assert {:error, _} = Apps.make("an emoji for a word", name: "../../etc")
      assert {:ok, _} = Apps.make("an emoji for a word", name: "emo")
      assert {:error, why} = Apps.make("an emoji for a word", name: "emo")
      assert why =~ "already"
    end

    test "a model still being built isn't used, and a block must be one of three" do
      assert {:error, why} = Apps.make("anything", model: "half")
      assert why =~ "still being built"
      assert {:error, _} = Apps.make("an emoji for a word", as: "spreadsheet")
    end
  end

  describe "run" do
    test "a board asks what it was made from, pinned to its model" do
      {:ok, app} = made("which docker containers are running")
      assert {:ok, %{"answer" => "ok"}} = Apps.run(app)
      assert_received {:whittle, ["run", "--json", "--model", "docker", "--", "which docker containers are running"], _}
    end

    test "what an answer settled goes back as --name=VALUE, so it can't become another option" do
      {:ok, app} = made("which docker containers are running")
      Apps.run(app, %{"settle" => %{"command" => "stop", "target" => "--yes", "count" => 2}, "yes" => true})

      assert_received {:whittle, args, _}

      assert args == [
               "run",
               "--json",
               "--model",
               "docker",
               "--command=stop",
               "--target=--yes",
               "--count",
               "2",
               "--yes",
               "--",
               "which docker containers are running"
             ]
    end

    test "an ask app sends what was typed, after --" do
      {:ok, app} = made("an emoji for a word")
      assert {:error, _} = Apps.run(app, %{"input" => "  "})
      Apps.run(app, %{"input" => "--help"})
      assert_received {:whittle, ["run", "--json", "--model", "emoji", "--", "--help"], _}
    end

    test "pasted text is a file in a folder of its own, gone afterwards" do
      {:ok, app} = made("hide private things")
      Apps.run(app, %{"text" => "mail ana@example.com"})

      assert_received {:whittle, args, %{"pasted.txt" => "mail ana@example.com"}}
      assert args == ["run", "--json", "--model", "leak-guard", "--file", "pasted.txt", "--", "hide private things"]
      assert File.ls!(Path.join(Apps.home(), "tmp")) == []
    end
  end

  describe "server" do
    setup do
      {:ok, app} = made("an emoji for a word", name: "emo")
      {:ok, app: app, key: Server.prepare(4749)}
    end

    defp call(conn), do: Server.call(conn, Server.init([]))
    defp here(conn), do: %{conn | host: "127.0.0.1", port: 4749}

    test "its pages carry the key, and what's in an app is escaped" do
      {:ok, _} = made("an emoji for a word", name: "xss", title: "</script><b>hi")
      conn = conn(:get, "/a/xss") |> here() |> call()

      assert conn.status == 200
      refute conn.resp_body =~ "</script><b>"
      assert conn.resp_body =~ "&lt;/script&gt;&lt;b&gt;hi"
    end

    test "runs with the key", %{key: key} do
      conn =
        conn(:post, "/a/emo/run", JSON.encode!(%{input: "cat"}))
        |> here()
        |> put_req_header("content-type", "application/json")
        |> put_req_header("x-micro-key", key)
        |> call()

      assert conn.status == 200
      assert JSON.decode!(conn.resp_body)["answer"] == "ok"
    end

    test "runs nothing without the key" do
      conn =
        conn(:post, "/a/emo/run", JSON.encode!(%{input: "cat"})) |> here() |> put_req_header("content-type", "application/json") |> call()

      assert conn.status == 403
      refute_received {:whittle, _, _}
    end

    test "turns away another site, and another host name", %{key: key} do
      other =
        conn(:post, "/a/emo/run", "{}")
        |> here()
        |> put_req_header("origin", "https://evil.example")
        |> put_req_header("x-micro-key", key)
        |> call()

      assert other.status == 403

      rebound = conn(:get, "/a/emo") |> Map.merge(%{host: "evil.example", port: 4749}) |> call()
      assert rebound.status == 403
      refute_received {:whittle, _, _}
    end
  end
end
