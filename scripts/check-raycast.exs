#!/usr/bin/env elixir
# Checks the Raycast extension without installing anything:
# every command and widget in package.json has its file, the icon is there,
# each file parses (with node, if it's installed), and nothing reaches past Whittle
# and Whittle Assistant.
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

  # What the extension may reach: `whittle serve` and Whittle Assistant, on this Mac.
  @local ["127.0.0.1:4748", "127.0.0.1:4749"]
  @assistant ~s(const ASSISTANT = "http://127.0.0.1:4749";)
  # The programs it may start.
  @programs [~s("whittle"), ~s("whittle-assistant")]

  # The extension runs outside Whittle's sandbox, so it may only talk to Whittle and Whittle Assistant.
  defp no_way_out(file) do
    code = File.read!(file)

    # The one way out: opening a page on GitHub or Linear that someone chose, in their browser.
    code =
      if Path.basename(file) == "control.js",
        do: String.replace(code, "/^https:\\/\\/(github\\.com|linear\\.app)\\//.test(row.url) ? h(Action.OpenInBrowser", ""),
        else: code

    hosts = for [_, host] <- Regex.scan(~r{https?://([^/"'`]+)}, code), host not in @local, do: "#{file} names #{host}"

    # Every fetch goes to one of those, written out, or to ASSISTANT where it's defined as the assistant.
    fetches =
      for [_, to] <- Regex.scan(~r/\bfetch\(\s*([^,)]*)/, code),
          not (to =~ ~r{^["`]http://127\.0\.0\.1:474[89]/} or (String.starts_with?(to, "`${ASSISTANT}") and code =~ @assistant)),
          do: "#{file} fetches #{to}"

    # Called as the extension calls them, after taking them from child_process; a regex's .exec isn't one.
    programs =
      for [_, program] <- Regex.scan(~r/(?<![\w.])(?:execFile|spawn|exec|execSync|execFileSync|spawnSync|fork)\(\s*([^,)]*)/, code),
          program not in @programs,
          do: "#{file} runs #{program}"

    banned =
      if code =~ ~r/require\("(node:)?(https?|http2|net|dns|tls|dgram)"\)|WebSocket|XMLHttpRequest|EventSource|OpenInBrowser|\bAI\.ask/,
        do: ["#{file} reaches past Whittle"],
        else: []

    hosts ++ fetches ++ programs ++ banned
  end
end

CheckRaycast.run()
