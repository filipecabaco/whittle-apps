defmodule WhittleMicro.CLI do
  @moduledoc "The `whittle-micro` command."

  alias WhittleMicro.{Apps, Server}

  @help """
  whittle-micro makes micro apps: small pages that each ask one of Whittle's
  models on this Mac. Making one writes no code: Whittle picks the model, and
  the model's kind picks how the app looks.

    whittle-micro make "REQUEST"    make an app, such as "which docker containers are running"
        --name NAME                 what to call it (lowercase, numbers, dashes)
        --as board|ask|paste        how it looks: board runs the request and again every so often,
                                    ask takes what you type, paste takes text you paste
        --model NAME                which model, rather than the one Whittle picks
        --every SECONDS             how often a board runs again (30)
        --json                      print the app as JSON
    whittle-micro list [--json]     every app
    whittle-micro open NAME         open an app in the browser, starting the server if it isn't running
    whittle-micro serve             serve every app at http://127.0.0.1:4749 (--idle MINUTES, 0: never stop)
    whittle-micro remove NAME       forget an app
    whittle-micro version
  """

  def main(argv) do
    Logger.configure(level: :warning)
    if pwd = System.get_env("PWD"), do: File.cd(pwd)

    case run(argv) do
      :ok -> :ok
      {:ok, message} -> IO.puts(message)
      {:error, why} -> fail(why)
    end
  end

  defp fail(why) do
    IO.puts(:stderr, why)
    System.halt(1)
  end

  defp run([]), do: run(["help"])
  defp run([help]) when help in ["help", "--help", "-h"], do: {:ok, @help}
  defp run([version]) when version in ["version", "--version"], do: {:ok, to_string(Application.spec(:whittle_micro, :vsn))}

  defp run(["make" | rest]) do
    case OptionParser.parse(rest, strict: [name: :string, as: :string, model: :string, every: :integer, title: :string, json: :boolean]) do
      {opts, [request], []} ->
        with {:ok, app} <- Apps.make(request, opts) do
          if opts[:json],
            do: {:ok, JSON.encode!(app)},
            else: {:ok, "Made #{app["name"]}, #{looks(app)}, asking #{app["model"]}.\nOpen it: whittle-micro open #{app["name"]}"}
        end

      _ ->
        {:error, ~s(Try: whittle-micro make "which docker containers are running")}
    end
  end

  defp run(["list", "--json"]), do: {:ok, JSON.encode!(Apps.list())}

  defp run(["list"]) do
    case Apps.list() do
      [] ->
        {:ok, ~s(No apps yet. Make one: whittle-micro make "which docker containers are running")}

      apps ->
        {:ok, Enum.map_join(apps, "\n", &"#{String.pad_trailing(&1["name"], 24)} #{&1["block"]}, asks #{&1["model"]}: #{&1["title"]}")}
    end
  end

  defp run(["remove", name]), do: with({:ok, app} <- Apps.remove(name), do: {:ok, "Removed #{app["name"]}."})

  defp run(["open", name]) do
    with {:ok, app} <- Apps.get(name) do
      url = "http://127.0.0.1:#{Server.port()}/a/#{app["name"]}"

      if Server.serving?() do
        browse(url)
        {:ok, "Opened #{url}"}
      else
        serve(Server.port(), 60, url)
      end
    end
  end

  defp run(["serve" | rest]) do
    case OptionParser.parse(rest, strict: [port: :integer, idle: :integer]) do
      {opts, [], []} -> serve(opts[:port] || Server.port(), opts[:idle] || 60, nil)
      _ -> {:error, "Try: whittle-micro serve, or whittle-micro serve --idle 0"}
    end
  end

  defp run(_), do: {:error, "Try: whittle-micro help"}

  defp serve(port, idle, url) do
    {:ok, _} = Application.ensure_all_started(:bandit)

    case Server.start(port, if(idle > 0, do: idle)) do
      {:ok, _} ->
        IO.puts("Serving micro apps at http://127.0.0.1:#{port}#{if idle > 0, do: ", until #{idle} minutes pass unused"}. Ctrl-C stops it.")
        if url, do: browse(url)
        Process.sleep(:infinity)

      {:error, _} ->
        {:error, "Something else is using port #{port}. Stop it, or serve on another with --port."}
    end
  end

  defp looks(%{"block" => "board", "every" => every}), do: "a board that runs every #{every} seconds"
  defp looks(%{"block" => "ask"}), do: "a field to type in"
  defp looks(%{"block" => "paste"}), do: "a box to paste text in"

  defp browse(url), do: System.cmd("/usr/bin/open", [url], stderr_to_stdout: true)
end
