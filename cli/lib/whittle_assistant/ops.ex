defmodule WhittleAssistant.Ops do
  @moduledoc """
  Changing panels and widgets in plain words, through Whittle's `assistant`
  model (`models/assistant.json` in this repository). The model runs nothing:
  it only turns a message into one action, as JSON, such as

      {"do": "position", "widget": "battery", "position": "first"}

  and the assistant does it here, with the same checks as the page and the
  command. Removing a panel or a widget asks first: it comes back as a reply of
  kind `"confirm"`, done once the person agrees with `yes: true`.

  The model is only asked when the message talks about panels or widgets, and
  only when it's added (`whittle add`). Without it, the chat still makes widgets
  from "make a widget that…".
  """

  alias WhittleAssistant.{Panel, Whittle, Widgets}

  @model "assistant"
  @asks_first ~w(remove-panel remove)
  @words ~r/\b(panels?|dashboards?|widgets?|boards?|tiles?)\b/i

  @doc """
  Whether a message is about panels or widgets, so the model may take it: it
  says panel, dashboard or widget, or names one that's there, such as "put
  battery first".
  """
  def about?(text) do
    said = " " <> norm(text |> String.replace(~r/[^\p{L}\p{N}\s-]/u, " ")) <> " "

    Regex.match?(@words, text) or
      Enum.any?(names(), fn name -> String.length(name) >= 3 and String.contains?(said, " " <> name <> " ") end)
  end

  # Words too common to mean a widget on their own.
  @common ~w(what which that this with from show shows running there have when time list open my the and are for)

  # What people call the panels and widgets: names, titles, a widget's name as
  # words, and each of those words that isn't common.
  defp names do
    widgets = Widgets.list()

    words =
      widgets
      |> Enum.flat_map(&String.split(&1["name"], "-"))
      |> Enum.filter(&(String.length(&1) >= 4 and &1 not in @common))

    (Enum.map(Panel.list(), &norm(&1["name"])) ++
       Enum.flat_map(widgets, &[norm(&1["title"] || ""), &1["name"], String.replace(&1["name"], "-", " ")]) ++ words)
    |> Enum.uniq()
  end

  @doc "Whether the `assistant` model is added to Whittle."
  def added? do
    case Whittle.run(["list", "--json"]) do
      {:ok, models} when is_list(models) -> Enum.any?(models, &(&1["name"] == @model and !&1["draft"]))
      _ -> false
    end
  end

  @doc """
  Asks the model what a message wants done, and does it, on `panel` (the one
  the person is looking at) unless it names another. nil when it isn't an
  action, or the model can't be asked, so the chat answers it as usual.
  """
  def ask(text, panel \\ nil) do
    with true <- about?(text) and added?(),
         {:ok, %{"answer" => answer}} when is_binary(answer) <- Whittle.run(["run", "--json", "--model", @model, "--", text]),
         {:ok, %{"do" => what} = action} when what != "none" <- decode(answer) do
      case act(action, panel) do
        {:ok, reply} -> reply
        {:error, why} -> %{"kind" => "answer", "text" => why}
      end
    else
      _ -> nil
    end
  end

  defp decode(answer) do
    answer |> String.trim() |> String.replace(~r/^```(?:json)?\s*|\s*```$/, "") |> JSON.decode()
  end

  @doc """
  Does one action. Removing waits for `yes: true`: until then it's a reply of
  kind `"confirm"`, carrying the action to send back.
  """
  def act(action, panel \\ nil, opts \\ [])

  def act(%{"do" => what} = action, panel, opts) when what in @asks_first do
    if opts[:yes], do: run(action, panel), else: confirm(action, panel)
  end

  def act(%{"do" => _} = action, panel, _), do: run(action, panel)
  def act(_, _, _), do: {:error, "That isn't something the assistant can do."}

  defp confirm(%{"do" => "remove-panel"} = action, _) do
    with {:ok, p} <- panel_named(action["panel"]) do
      first = Panel.list() |> Enum.reject(&(&1["id"] == p["id"])) |> List.first()

      moved =
        cond do
          first == nil ->
            ""

          p["widgets"] == [] ->
            ""

          true ->
            " Its #{count(length(p["widgets"]), "widget")} #{if length(p["widgets"]) == 1, do: "moves", else: "move"} to #{first["name"]}."
        end

      {:ok,
       %{
         "kind" => "confirm",
         "text" => "Remove the panel #{p["name"]}?#{moved}",
         "yes" => "Remove #{p["name"]}",
         "action" => Map.put(action, "panel", p["id"])
       }}
    end
  end

  defp confirm(%{"do" => "remove"} = action, panel) do
    with {:ok, w} <- widget_named(action["widget"], panel) do
      {:ok,
       %{
         "kind" => "confirm",
         "text" => "Remove the widget #{w["title"]}? It goes from every panel and from Raycast.",
         "yes" => "Remove #{w["title"]}",
         "action" => Map.put(action, "widget", w["name"])
       }}
    end
  end

  defp run(%{"do" => "panels"}, _) do
    lines = for p <- Panel.list(), do: "#{p["name"]}: #{count(p["count"], "widget")}"
    {:ok, done("You have #{count(length(lines), "panel")}.\n" <> Enum.join(lines, "\n"))}
  end

  defp run(%{"do" => "widgets"} = action, _) do
    with {:ok, panels} <- if(action["panel"], do: with({:ok, p} <- panel_named(action["panel"]), do: {:ok, [p]}), else: {:ok, Panel.all()}) do
      text =
        Enum.map_join(panels, "\n\n", fn p ->
          case Panel.layout(p["id"], hidden: true) do
            [] ->
              "#{p["name"]}: nothing yet."

            ws ->
              "#{p["name"]}:\n" <>
                Enum.map_join(ws, "\n", &"#{&1["title"]} (#{&1["name"]}, #{if &1["hidden"], do: "hidden", else: &1["size"]})")
          end
        end)

      {:ok, done(text)}
    end
  end

  defp run(%{"do" => "add-panel", "name" => name}, _) do
    with {:ok, p} <- Panel.add(name), do: {:ok, done("Made the panel #{p["name"]}.", p["id"])}
  end

  defp run(%{"do" => "rename-panel", "name" => name} = action, _) do
    with {:ok, p} <- panel_named(action["panel"]),
         {:ok, p} <- Panel.put(p["id"], %{"name" => name}),
         do: {:ok, done("It's called #{p["name"]} now.", p["id"])}
  end

  defp run(%{"do" => "remove-panel"} = action, _) do
    with {:ok, p} <- panel_named(action["panel"]),
         {:ok, _} <- Panel.remove(p["id"]),
         do: {:ok, done("Removed the panel #{p["name"]}.", hd(Panel.list())["id"])}
  end

  defp run(%{"do" => "make", "request" => request} = action, panel) when is_binary(request) do
    with {:ok, on} <- if(action["panel"], do: panel_named(action["panel"]), else: Panel.get(panel)),
         {:ok, widget} <- Widgets.make(request, unique: true),
         {:ok, _} <- Panel.place(widget["name"], on["id"]) do
      note = if widget["note"], do: " It can't run yet: #{widget["note"]}", else: ""

      {:ok,
       %{
         "kind" => "widget",
         "widget" => widget,
         "panel" => on["id"],
         "text" => "Made #{widget["name"]}, asking #{widget["model"]}. It's on #{on["name"]}.#{note}"
       }}
    end
  end

  defp run(%{"do" => "remove"} = action, panel) do
    with {:ok, w} <- widget_named(action["widget"], panel),
         {:ok, _} <- Widgets.remove(w["name"]),
         do: {:ok, done("Removed #{w["title"]}.", panel)}
  end

  defp run(%{"do" => "move"} = action, panel) do
    with {:ok, w} <- widget_named(action["widget"], panel),
         {:ok, p} <- panel_named(action["panel"]),
         {:ok, _} <- Panel.place(w["name"], p["id"]),
         do: {:ok, done("#{w["title"]} is on #{p["name"]} now.", p["id"], w["name"])}
  end

  defp run(%{"do" => "size", "size" => size} = action, panel) do
    with {:ok, w} <- widget_named(action["widget"], panel),
         {:ok, p} <- home_of(w["name"], panel),
         {:ok, _} <- Panel.put(p["id"], %{"sizes" => %{w["name"] => size}}),
         do: {:ok, done("#{w["title"]} is #{size} now.", p["id"], w["name"])}
  end

  defp run(%{"do" => verb} = action, panel) when verb in ["hide", "show"] do
    with {:ok, w} <- widget_named(action["widget"], panel),
         {:ok, p} <- home_of(w["name"], panel),
         {:ok, _} <- Panel.hide(p["id"], w["name"], verb == "hide") do
      text =
        if verb == "hide",
          do: "#{w["title"]} is hidden on #{p["name"]}. Say show #{w["name"]} to put it back.",
          else: "#{w["title"]} is back on #{p["name"]}."

      {:ok, done(text, p["id"], if(verb == "show", do: w["name"]))}
    end
  end

  defp run(%{"do" => "position", "position" => at} = action, panel) do
    with {:ok, w} <- widget_named(action["widget"], panel),
         {:ok, p} <- home_of(w["name"], panel),
         {:ok, _} <- Panel.position(p["id"], w["name"], at) do
      where = if is_integer(at), do: "number #{at}", else: at
      {:ok, done("#{w["title"]} is #{where} on #{p["name"]} now.", p["id"], w["name"])}
    end
  end

  defp run(_, _), do: {:error, "The assistant model asked for something the assistant can't do. Try saying it another way."}

  defp done(text, panel \\ nil, widget \\ nil) do
    %{"kind" => "done", "text" => text}
    |> then(&if(panel, do: Map.put(&1, "panel", panel), else: &1))
    |> then(&if(widget, do: Map.put(&1, "highlight", widget), else: &1))
  end

  # ---- Names as people say them ----

  @doc false
  # A panel by its id or name, any case, or a word of its name.
  def panel_named(said) when is_binary(said) do
    panels = Panel.all()
    key = norm(said)

    found =
      Enum.find(panels, &(&1["id"] == said)) || Enum.find(panels, &(norm(&1["name"]) == key)) ||
        Enum.find(panels, &(slug(&1["name"]) == slug(said))) || one(Enum.filter(panels, &String.contains?(norm(&1["name"]), key)))

    if found, do: {:ok, found}, else: {:error, "There's no panel called #{said}. Make it: add a panel called #{said}"}
  end

  def panel_named(_), do: {:error, "Say which panel."}

  @doc false
  # A widget by its name or title, or a word of either: on the panel shown first.
  def widget_named(said, panel \\ nil)

  def widget_named(said, panel) when is_binary(said) do
    widgets = Widgets.list()

    here =
      case Panel.get(panel),
        do: (
          {:ok, p} -> p["widgets"]
          _ -> []
        )

    key = norm(said)
    s = slug(said)

    exact =
      Enum.find(widgets, &(&1["name"] == said or &1["name"] == s)) || Enum.find(widgets, &(norm(&1["title"] || "") == key))

    loose = Enum.filter(widgets, &(String.contains?(&1["name"], s) or String.contains?(norm(&1["title"] || ""), key)))
    loose = if Enum.any?(loose, &(&1["name"] in here)), do: Enum.filter(loose, &(&1["name"] in here)), else: loose

    cond do
      exact -> {:ok, exact}
      w = one(loose) -> {:ok, w}
      loose == [] -> {:error, "There's no widget called #{said}."}
      true -> {:error, "Which one? #{Enum.map_join(loose, ", ", & &1["name"])}"}
    end
  end

  def widget_named(_, _), do: {:error, "Say which widget."}

  # The panel to change a widget on: the one shown, if it's there, or the first it's on.
  defp home_of(name, panel) do
    case Panel.get(panel) do
      {:ok, p} -> if name in p["widgets"], do: {:ok, p}, else: Panel.get(Panel.of(name))
      error -> error
    end
  end

  defp one([only]), do: only
  defp one(_), do: nil

  defp norm(text), do: text |> String.downcase() |> String.trim() |> String.replace(~r/\s+/, " ")
  defp slug(text), do: text |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-") |> String.trim("-")

  defp count(1, word), do: "1 #{word}"
  defp count(n, word), do: "#{n} #{word}s"
end
