defmodule WhittleApps.CLI do
  @moduledoc "The `whittle-apps` command."

  alias WhittleApps.{Apps, Server, Whittle}

  @help """
  whittle-apps: apps on Whittle's models, all on this Mac.

    whittle-apps status        what's installed: Whittle, the Raycast extension, micro apps
    whittle-apps raycast       have Raycast import the extension again (Raycast asks first)
    whittle-apps micro ...     small apps, each a page that asks one of Whittle's models
    whittle-apps version

  Install or update everything:
    #{WhittleApps.install()}

  See: whittle-apps micro help
  """

  @micro """
  whittle-apps micro makes micro apps: small pages that each ask one of Whittle's
  models on this Mac. Making one writes no code: Whittle picks the model, and
  the model's kind picks how the app looks. A board's page is designed from
  what its model first answers. When Whittle's sorting finds no small model,
  its large model picks one and the short request to send it, or, if none can,
  the app asks the large model itself.

    whittle-apps micro make "REQUEST"   make an app, such as "which docker containers are running"
        --name NAME                     what to call it (lowercase, numbers, dashes)
        --as board|ask|paste            how it looks: board runs the request and again every so often,
                                        ask takes what you type, paste takes text you paste
        --model NAME                    which model, rather than the one Whittle picks (large: Whittle's large model)
        --every SECONDS                 how often a board runs again (30)
        --view FILE                     how it looks, as a tree of components (- reads it from stdin)
        --plain                         keep the block's look, rather than design a board's page
        --json                          print the app as JSON
    whittle-apps micro list [--json]    every app
    whittle-apps micro open NAME        open an app in the browser, starting the server if it isn't running
    whittle-apps micro serve            serve every app at http://127.0.0.1:4749 (--idle MINUTES, 0: never stop)
    whittle-apps micro remove NAME      forget an app

  How apps look: a tree of components, like shadcn/ui's, that any app can use.
    whittle-apps micro components [--json]   every component, its props and an example
    whittle-apps micro view NAME             an app's tree, as JSON
    whittle-apps micro view NAME FILE        give an app a new tree (- reads it from stdin), checked first
    whittle-apps micro design NAME           design a board's page again, from what its model answers now
    whittle-apps micro check FILE            check a tree without keeping it
    The gallery, with System, Light and Dark: http://127.0.0.1:4749/kit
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
  defp run([version]) when version in ["version", "--version"], do: {:ok, version()}
  defp run(["status"]), do: {:ok, status()}

  defp run(["raycast"]) do
    case WhittleApps.raycast_version() do
      {:ok, _} ->
        browse(WhittleApps.import_link())

        {:ok,
         """
         Raycast will ask to import Whittle. Then, for the widgets, run Manage Widgets in Raycast.
         If nothing opens, run Import Extension in Raycast and choose:
           #{WhittleApps.raycast()}
         Raycast keeps its own copy. To update it: #{WhittleApps.install()}\
         """}

      :error ->
        {:error, "The Raycast extension isn't installed. Install it: #{WhittleApps.install()}"}
    end
  end

  defp run(["micro"]), do: {:ok, @micro}
  defp run(["micro", help]) when help in ["help", "--help", "-h"], do: {:ok, @micro}
  defp run(["micro" | rest]), do: micro(rest)

  # The commands micro apps had when they were whittle-micro, so they say where they went.
  defp run([old | _]) when old in ~w(make list open serve remove components view design check),
    do: {:error, "That's a micro app command now: whittle-apps micro #{old}"}

  defp run(_), do: {:error, "Try: whittle-apps help"}

  defp version, do: to_string(Application.spec(:whittle_apps, :vsn))

  defp status do
    whittle =
      case Whittle.run(["list", "--json"]) do
        {:ok, models} when is_list(models) -> "answers, with #{length(models)} models"
        {:error, why} -> why
        _ -> "answered in a way whittle-apps doesn't know. Update it."
      end

    raycast =
      case WhittleApps.raycast_version() do
        {:ok, version} -> "#{version}, in #{WhittleApps.raycast()}. Import it again: whittle-apps raycast"
        :error -> "not installed"
      end

    apps = Apps.list()
    serving = if Server.serving?(), do: "serving at http://127.0.0.1:#{Server.port()}", else: "not serving"

    """
    whittle-apps  #{version()}
    Whittle       #{whittle}
    Raycast       #{raycast}
    Micro apps    #{length(apps)} in #{Apps.home()}, #{serving}

    Update everything: #{WhittleApps.install()}\
    """
  end

  defp micro(["make" | rest]) do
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
               "Made #{app["name"]}, #{looks(app)}, asking #{app["model"]}#{routed(app)}.#{designed(app)}#{note(app)}\nOpen it: whittle-apps micro open #{app["name"]}"}
        end

      _ ->
        {:error, ~s(Try: whittle-apps micro make "which docker containers are running")}
    end
  end

  defp micro(["list", "--json"]), do: {:ok, JSON.encode!(Apps.list())}

  defp micro(["components", "--json"]), do: {:ok, JSON.encode!(WhittleApps.Kit.catalog())}

  defp micro(["components"]) do
    lines =
      for c <- WhittleApps.Kit.catalog() do
        props = c["props"] |> Map.keys() |> Enum.sort() |> Enum.join(", ")

        "#{String.pad_trailing(c["name"], 11)} #{c["about"]}#{if props != "", do: "\n            props: #{props}"}#{if c["children"], do: " (takes children)"}"
      end

    {:ok, Enum.join(lines, "\n") <> "\n\nAs JSON, with examples: whittle-apps micro components --json. Drawn: http://127.0.0.1:4749/kit"}
  end

  defp micro(["view", name]), do: with({:ok, app} <- Apps.get(name), do: {:ok, JSON.encode!(app["view"])})

  defp micro(["view", name, file]) do
    with {:ok, view} <- tree(file),
         {:ok, app} <- Apps.put_view(name, view),
         do: {:ok, "#{app["name"]} looks new. Reload its page to see it."}
  end

  defp micro(["design", name]) do
    with {:ok, app} <- Apps.design(name) do
      {:ok,
       if(app["designed"],
         do: "Designed #{app["name"]}.#{designed(app)} Reload its page to see it.",
         else: "#{app["name"]} has nothing to design from, so it keeps its block's look."
       )}
    end
  end

  defp micro(["check", file]),
    do: with({:ok, view} <- tree(file), :ok <- WhittleApps.Kit.check(view), do: {:ok, "It's a view the kit can draw."})

  defp micro(["list"]) do
    case Apps.list() do
      [] ->
        {:ok, ~s(No apps yet. Make one: whittle-apps micro make "which docker containers are running")}

      apps ->
        {:ok, Enum.map_join(apps, "\n", &"#{String.pad_trailing(&1["name"], 24)} #{&1["block"]}, asks #{&1["model"]}: #{&1["title"]}")}
    end
  end

  defp micro(["remove", name]), do: with({:ok, app} <- Apps.remove(name), do: {:ok, "Removed #{app["name"]}."})

  defp micro(["open", name]) do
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

  defp micro(["serve" | rest]) do
    case OptionParser.parse(rest, strict: [port: :integer, idle: :integer]) do
      {opts, [], []} -> serve(opts[:port] || Server.port(), opts[:idle] || 60, nil)
      _ -> {:error, "Try: whittle-apps micro serve, or whittle-apps micro serve --idle 0"}
    end
  end

  defp micro(_), do: {:error, "Try: whittle-apps micro help"}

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

  defp routed(%{"described" => d, "request" => r}) when is_binary(d), do: " with \"#{r}\", as the large model put it"
  defp routed(_), do: ""

  defp note(%{"note" => note, "name" => name}) when is_binary(note),
    do: "\nIt can't run yet. #{note}\nThen design its page from real data: whittle-apps micro design #{name}"

  defp note(_), do: ""

  defp designed(%{"designed" => about}), do: " Its page shows #{about}."
  defp designed(_), do: ""

  defp looks(%{"block" => "board", "every" => every}), do: "a board that runs every #{every} seconds"
  defp looks(%{"block" => "ask"}), do: "a field to type in"
  defp looks(%{"block" => "paste"}), do: "a box to paste text in"

  defp browse(url), do: System.cmd("/usr/bin/open", [url], stderr_to_stdout: true)
end
