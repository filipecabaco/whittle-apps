#!/usr/bin/env elixir
# Checks the Raycast extension without installing anything:
# every command and widget in package.json has its file, the icon is there,
# each file parses (with node, if it's installed), and nothing reaches past Whittle.
#
#   elixir scripts/check-raycast.exs

defmodule CheckRaycast do
  @dir Path.expand("../raycast", __DIR__)

  def run do
    manifest = @dir |> Path.join("package.json") |> File.read!() |> JSON.decode!()
    files = Path.wildcard(Path.join(@dir, "**/*.js"))

    problems =
      Enum.flat_map(manifest["commands"], &missing("#{&1["name"]}.js")) ++
        Enum.flat_map(manifest["widgets"] || [], &missing("widgets/#{&1["name"]}.js")) ++
        missing("assets/#{manifest["icon"]}") ++
        Enum.flat_map(files, &parses/1) ++
        Enum.flat_map(files, &no_way_out/1)

    case problems do
      [] ->
        IO.puts("ok: #{length(manifest["commands"])} commands, #{length(manifest["widgets"] || [])} widgets, #{length(files)} files")

      _ ->
        Enum.each(problems, &IO.puts(:stderr, &1))
        System.halt(1)
    end
  end

  defp missing(file), do: if(File.exists?(Path.join(@dir, file)), do: [], else: ["missing: raycast/#{file}"])

  defp parses(file) do
    case System.find_executable("node") do
      nil ->
        []

      node ->
        case System.cmd(node, ["--check", file], stderr_to_stdout: true) do
          {_, 0} -> []
          {out, _} -> ["doesn't parse: #{file}\n#{out}"]
        end
    end
  end

  # The extension runs outside Whittle's sandbox, so it may only talk to Whittle.
  defp no_way_out(file) do
    code = File.read!(file)

    # The one way out: opening a page on GitHub or Linear that someone chose, in their browser.
    code =
      if Path.basename(file) == "control.js",
        do: String.replace(code, "/^https:\\/\\/(github\\.com|linear\\.app)\\//.test(row.url) ? h(Action.OpenInBrowser", ""),
        else: code

    hosts = for [_, host] <- Regex.scan(~r{https?://([^/:"'`]+)}, code), host != "127.0.0.1", do: "#{file} names #{host}"

    banned =
      if code =~ ~r/require\("(node:)?(https?|net|dns|tls|dgram)"\)|WebSocket|XMLHttpRequest|OpenInBrowser|\bAI\.ask/,
        do: ["#{file} reaches past Whittle"],
        else: []

    hosts ++ banned
  end
end

CheckRaycast.run()
