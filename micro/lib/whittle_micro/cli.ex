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
        --view FILE                 how it looks, as a tree of components (- reads it from stdin)
        --plain                     keep the block's look, rather than design a board's page from its first answer
        --json                      print the app as JSON
    whittle-micro list [--json]     every app
    whittle-micro open NAME         open an app in the browser, starting the server if it isn't running
    whittle-micro serve             serve every app at http://127.0.0.1:4749 (--idle MINUTES, 0: never stop)
    whittle-micro remove NAME       forget an app

  How apps look: a tree of components, like shadcn/ui's, that any app can use.
    whittle-micro components [--json]   every component, its props and an example
    whittle-micro view NAME             an app's tree, as JSON
    whittle-micro view NAME FILE        give an app a new tree (- reads it from stdin), checked first
    whittle-micro design NAME           design a board's page again, from what its model answers now
    whittle-micro check FILE            check a tree without keeping it
    The gallery, with System, Light and Dark: http://127.0.0.1:4749/kit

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
    case OptionParser.parse(rest,
           strict: [
             name: :string,
             as: :string,
             model: :string,
             every: :integer,
             title: :string,
             view: :string,
             plain: :boolean,
             json: :boolean
           ]
         ) do
      {opts, [request], []} ->
        with {:ok, view} <- if(opts[:view], do: tree(opts[:view]), else: {:ok, nil}),
             {:ok, app} <- Apps.make(request, Keyword.put(opts, :view, view)) do
          if opts[:json],
            do: {:ok, JSON.encode!(app)},
            else:
              {:ok,
               "Made #{app["name"]}, #{looks(app)}, asking #{app["model"]}.#{designed(app)}\nOpen it: whittle-micro open #{app["name"]}"}
        end

      _ ->
        {:error, ~s(Try: whittle-micro make "which docker containers are running")}
    end
  end

  defp run(["list", "--json"]), do: {:ok, JSON.encode!(Apps.list())}

  defp run(["components", "--json"]), do: {:ok, JSON.encode!(WhittleMicro.Kit.catalog())}

  defp run(["components"]) do
    lines =
      for c <- WhittleMicro.Kit.catalog() do
        props = c["props"] |> Map.keys() |> Enum.sort() |> Enum.join(", ")

        "#{String.pad_trailing(c["name"], 11)} #{c["about"]}#{if props != "", do: "\n            props: #{props}"}#{if c["children"], do: " (takes children)"}"
      end

    {:ok, Enum.join(lines, "\n") <> "\n\nAs JSON, with examples: whittle-micro components --json. Drawn: http://127.0.0.1:4749/kit"}
  end

  defp run(["view", name]), do: with({:ok, app} <- Apps.get(name), do: {:ok, JSON.encode!(app["view"])})

  defp run(["view", name, file]) do
    with {:ok, view} <- tree(file),
         {:ok, app} <- Apps.put_view(name, view),
         do: {:ok, "#{app["name"]} looks new. Reload its page to see it."}
  end

  defp run(["design", name]) do
    with {:ok, app} <- Apps.design(name) do
      {:ok,
       if(app["designed"],
         do: "Designed #{app["name"]}.#{designed(app)} Reload its page to see it.",
         else: "#{app["name"]} has nothing to design from, so it keeps its block's look."
       )}
    end
  end

  defp run(["check", file]),
    do: with({:ok, view} <- tree(file), :ok <- WhittleMicro.Kit.check(view), do: {:ok, "It's a view the kit can draw."})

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

  # A tree of components from a file, or from stdin with -.
  defp tree(file) do
    read = if file == "-", do: {:ok, IO.read(:stdio, :eof)}, else: File.read(file)

    with {:ok, body} when is_binary(body) <- read, {:ok, tree} <- JSON.decode(body) do
      {:ok, tree}
    else
      {:error, %JSON.DecodeError{}} -> {:error, "#{file} isn't JSON."}
      {:error, reason} when is_atom(reason) -> {:error, "Couldn't read #{file}: #{:file.format_error(reason)}"}
      _ -> {:error, "Couldn't read #{file}."}
    end
  end

  defp designed(%{"designed" => about}), do: " Its page shows #{about}."
  defp designed(_), do: ""

  defp looks(%{"block" => "board", "every" => every}), do: "a board that runs every #{every} seconds"
  defp looks(%{"block" => "ask"}), do: "a field to type in"
  defp looks(%{"block" => "paste"}), do: "a box to paste text in"

  defp browse(url), do: System.cmd("/usr/bin/open", [url], stderr_to_stdout: true)
end
