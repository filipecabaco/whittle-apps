defmodule WhittleAssistant.Design do
  @moduledoc """
  Designs a board's page from what its model answered the first time, so
  `whittle-assistant widget make` alone gives an app a page that fits its data. It writes
  no code and asks no model: it reads the answer's shape and composes the kit's
  components, which the page then fills with every new answer.

  - A few readings, each a name and a value (battery, the time somewhere): a
    grid of stats.
  - A list (containers, pull requests): a count, then a table whose columns are
    the fields Whittle chose to show, named as the command named them.
  - Anything else, or no answer: the block's own look.
  """

  alias WhittleAssistant.Kit

  @slots ~w(title subtitle tag date group)
  @few 8

  @doc """
  A tree for `app` from `answer`, a `whittle run --json` reply, and a few words
  on what it shows: `{tree, about}`, or nil when the block's own look fits better.
  """
  def board(app, %{"status" => "done", "view" => %{"rows" => [_ | _] = rows}}) do
    {tree, about} =
      if readings?(rows),
        do: {readings(app, rows), "#{Enum.map_join(rows, ", ", & &1["title"])} as #{plural(length(rows), "stat")}"},
        else: {table(app, rows), "a count and a table, with #{columns(rows) |> Enum.map_join(", ", & &1["label"])}"}

    if Kit.check(tree) == :ok, do: {tree, about}
  end

  def board(_, _), do: nil

  @doc """
  A tree for one answer in the chat: readings as stats, a list as a table, both
  filled from `result`, and anything else (text, an error, a question, a change
  to agree to) as Whittle gave it.
  """
  def inline(%{"status" => "done", "view" => %{"rows" => [_ | _] = rows}}) do
    if readings?(rows) do
      [
        %{
          "type" => "grid",
          "props" => %{"columns" => min(length(rows), 4)},
          "children" => [
            %{
              "each" => "result.view.rows",
              "as" => "row",
              "children" => [%{"type" => "stat", "props" => %{"label" => "{{row.title}}", "value" => "{{row.tag}}"}}]
            }
          ]
        }
      ]
    else
      [%{"type" => "table", "props" => %{"rows" => "{{result.view.rows}}", "columns" => columns(rows), "empty" => "Nothing right now."}}]
    end
  end

  def inline(_), do: [%{"type" => "result"}]

  # Whittle gives a reading exactly two fields, Name and Value (battery, the time
  # in a city); a list keeps the command's own columns (Names, Status).
  defp readings?(rows), do: length(rows) <= @few and Enum.all?(rows, &match?([["Name", _], ["Value", _]], &1["fields"]))

  defp readings(app, rows) do
    grid = %{
      "type" => "grid",
      "props" => %{"columns" => min(length(rows), 4)},
      "children" => [
        %{
          "each" => "result.view.rows",
          "as" => "row",
          "children" => [%{"type" => "stat", "props" => %{"label" => "{{row.title}}", "value" => "{{row.tag}}"}}]
        }
      ]
    }

    [header(app), tabs("Now", grid)]
  end

  defp table(app, rows) do
    columns = columns(rows)

    [
      header(app),
      %{
        "type" => "grid",
        "props" => %{"columns" => 2},
        "children" => [
          %{"type" => "stat", "props" => %{"label" => "How many", "value" => "{{result.view.rows.length}}", "hint" => "right now"}},
          %{"type" => "stat", "props" => %{"label" => "Asks", "value" => app["model"], "tone" => "muted"}}
        ]
      },
      tabs("Table", %{
        "type" => "table",
        "props" => %{"rows" => "{{result.view.rows}}", "columns" => columns, "empty" => "Nothing right now."}
      })
    ]
  end

  # The designed part first; the answer as Whittle gave it next, which also
  # shows errors, questions and changes waiting for a yes.
  defp tabs(label, part) do
    %{
      "type" => "tabs",
      "children" => [
        %{"type" => "tab", "props" => %{"label" => label}, "children" => [part]},
        %{"type" => "tab", "props" => %{"label" => "As Whittle said it"}, "children" => [%{"type" => "result"}]}
      ]
    }
  end

  defp header(app) do
    %{
      "type" => "stack",
      "props" => %{"direction" => "row", "gap" => "sm", "align" => "center"},
      "children" => [
        %{"type" => "button", "props" => %{"label" => "Run again", "action" => "refresh", "variant" => "outline"}},
        %{"type" => "updated"},
        %{"type" => "badge", "props" => %{"text" => every(app["every"]), "variant" => "outline"}}
      ]
    }
  end

  @doc "How often a board runs again, as its badge says it: every 30 s, every 5 min, every 1 h."
  def every(seconds) when is_integer(seconds) and seconds >= 3600 and rem(seconds, 3600) == 0, do: "every #{div(seconds, 3600)} h"
  def every(seconds) when is_integer(seconds) and seconds >= 60 and rem(seconds, 60) == 0, do: "every #{div(seconds, 60)} min"
  def every(seconds), do: "every #{seconds} s"

  @doc "Whether a badge's text is one `every/1` wrote."
  def every?(text), do: is_binary(text) and Regex.match?(~r/^every \d+ (s|min|h)$/, text)

  # A column for each slot some row fills; the state or kind as a badge.
  defp columns(rows) do
    @slots
    |> Enum.filter(fn slot -> Enum.any?(rows, &filled(&1, slot)) end)
    |> Enum.map(fn slot ->
      column = %{"key" => slot, "label" => label(hd(rows), slot) || String.capitalize(slot)}
      if slot == "tag", do: Map.put(column, "badge", true), else: column
    end)
  end

  defp plural(1, word), do: "a #{word}"
  defp plural(n, word), do: "#{n} #{word}s"

  defp filled(row, slot), do: row[slot] not in [nil, ""]

  # The name the command gave the field Whittle put in this slot, such as Names or Status.
  defp label(row, slot) do
    value = row[slot]

    with true <- value not in [nil, ""],
         {name, _} <- Enum.find(List.wrap(row["fields"]), fn pair -> match?([_, ^value], pair) end) |> pair() do
      name
    else
      _ -> nil
    end
  end

  defp pair([name, value]), do: {name, value}
  defp pair(_), do: nil
end
