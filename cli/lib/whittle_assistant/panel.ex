defmodule WhittleAssistant.Panel do
  @moduledoc """
  Panels: named sets of widgets, such as "My Machine", "Docker" and "Work". Each
  keeps its widgets in order, how wide each is, and which are hidden. They're one
  small JSON file, `panel.json`, beside the widgets:

      {"panels": [
        {"id": "main", "name": "Main", "widgets": ["battery"], "sizes": {}, "hidden": []},
        {"id": "docker", "name": "Docker", "widgets": ["containers"], "sizes": {"containers": "wide"}, "hidden": []}
      ]}

  A widget that's on no panel shows on the first one, so a widget made anywhere
  (the chat, the command, Raycast) lands somewhere, and one that's gone is left
  out. There's always at least one panel. The file from before panels had names,
  `{"order", "sizes", "hidden"}`, is read as the first panel, "Main".
  """

  alias WhittleAssistant.Widgets

  @sizes ~w(small medium wide)
  @first %{"id" => "main", "name" => "Main", "widgets" => [], "sizes" => %{}, "hidden" => []}

  def sizes, do: @sizes

  def path, do: Path.join(WhittleAssistant.home(), "panel.json")

  @doc "Every panel, in order, each with the widgets on it. A widget on no panel is on the first."
  def all do
    panels = stored()
    names = Enum.map(Widgets.list(), & &1["name"])
    placed = panels |> Enum.flat_map(& &1["widgets"]) |> MapSet.new()
    loose = Enum.reject(names, &MapSet.member?(placed, &1))
    known = MapSet.new(names)

    panels
    |> Enum.map(fn p -> Map.update!(p, "widgets", fn ws -> Enum.filter(ws, &MapSet.member?(known, &1)) end) end)
    |> List.update_at(0, &Map.update!(&1, "widgets", fn ws -> ws ++ loose end))
  end

  @doc "The panels, for a list: id, name and how many widgets show on each."
  def list do
    for p <- all(), do: %{"id" => p["id"], "name" => p["name"], "count" => length(p["widgets"] -- p["hidden"])}
  end

  @doc "One panel, by its id. With no id, the first."
  def get(id \\ nil)
  def get(nil), do: {:ok, hd(all())}

  def get(id) do
    case Enum.find(all(), &(&1["id"] == id)) do
      nil -> {:error, "There's no panel called #{inspect(id)}. See them: whittle-assistant panel"}
      panel -> {:ok, panel}
    end
  end

  @doc """
  The widgets on a panel, in order, each with its `"size"`. Hidden ones are left
  out unless `hidden: true`, when they come last with `"hidden" => true`.
  """
  def layout(id \\ nil, opts \\ []) do
    case get(id) do
      {:ok, panel} ->
        by_name = Map.new(Widgets.list(), &{&1["name"], &1})
        widgets = Enum.flat_map(panel["widgets"], &List.wrap(by_name[&1]))
        {shown, hidden} = Enum.split_with(widgets, &(&1["name"] not in panel["hidden"]))
        sized = fn w, h -> w |> Map.put("size", panel["sizes"][w["name"]] || "medium") |> Map.put("hidden", h) end
        Enum.map(shown, &sized.(&1, false)) ++ if(opts[:hidden], do: Enum.map(hidden, &sized.(&1, true)), else: [])

      _ ->
        []
    end
  end

  @doc "A new panel, last, named `name`. Its id comes from the name."
  def add(name) do
    with {:ok, name} <- named(name) do
      panels = all()
      ids = Enum.map(panels, & &1["id"])
      slug = slug(name)
      id = Enum.find([slug | for(n <- 2..99, do: "#{String.slice(slug, 0, 36)}-#{n}")], &(&1 not in ids))
      panel = Map.merge(@first, %{"id" => id, "name" => name})
      write!(panels ++ [panel])
      {:ok, panel}
    end
  end

  @doc """
  Changes a panel: any of `"name"`, `"order"` (its widgets' names), `"sizes"`
  (name to size) and `"hidden"` (names). Its widgets that `order` leaves out keep
  their place after the rest. Every name must be a widget on it, and every size
  one of #{inspect(@sizes)}.
  """
  def put(id, %{} = change) do
    panels = all()

    with {:ok, panel} <- find(panels, id),
         on = MapSet.new(panel["widgets"]),
         {:ok, name} <- if(Map.has_key?(change, "name"), do: named(change["name"]), else: {:ok, panel["name"]}),
         {:ok, order} <- names(change, "order", panel["widgets"], on),
         {:ok, hidden} <- names(change, "hidden", panel["hidden"], on),
         {:ok, sizes} <- sizes(change["sizes"], panel["sizes"], on) do
      order = Enum.uniq(order)
      panel = %{panel | "name" => name, "widgets" => order ++ (panel["widgets"] -- order), "sizes" => sizes, "hidden" => Enum.uniq(hidden)}
      write!(Enum.map(panels, &if(&1["id"] == panel["id"], do: panel, else: &1)))
      {:ok, panel}
    end
  end

  def put(_, _), do: {:error, "That isn't a change to a panel."}

  @doc "Removes a panel. Its widgets aren't removed: they go to the first panel. The last panel stays."
  def remove(id) do
    panels = all()

    with {:ok, panel} <- find(panels, id) do
      case Enum.reject(panels, &(&1["id"] == panel["id"])) do
        [] ->
          {:error, "That's the only panel, so it stays. Rename it instead."}

        [first | rest] ->
          moved = Enum.reject(panel["widgets"], &(&1 in first["widgets"]))
          write!([%{first | "widgets" => first["widgets"] ++ moved} | rest])
          {:ok, panel}
      end
    end
  end

  @doc "Puts a widget on a panel, last. With `from`, it leaves that panel; otherwise it leaves every other one."
  def place(widget, id, from \\ :all) do
    panels = all()

    with {:ok, panel} <- find(panels, id),
         true <- Enum.any?(panels, &(widget in &1["widgets"])) || {:error, "There's no widget called #{inspect(widget)}."} do
      write!(
        Enum.map(panels, fn p ->
          cond do
            p["id"] == panel["id"] -> if(widget in p["widgets"], do: p, else: %{p | "widgets" => p["widgets"] ++ [widget]})
            from == :all or p["id"] == from -> drop(p, widget)
            true -> p
          end
        end)
      )

      {:ok, panel}
    end
  end

  @doc """
  Puts a widget at a place on its panel: `"first"`, `"last"`, or a number
  counted from 1. A number past the end is last.
  """
  def position(id, widget, at) do
    with {:ok, panel} <- get(id) do
      rest = List.delete(panel["widgets"], widget)

      index =
        case at do
          "first" -> 0
          "last" -> length(rest)
          n when is_integer(n) and n >= 1 -> min(n - 1, length(rest))
          _ -> nil
        end

      cond do
        widget not in panel["widgets"] -> {:error, "#{widget} isn't on #{panel["name"]}."}
        index == nil -> {:error, "A position is first, last, or a number from 1."}
        true -> put(panel["id"], %{"order" => List.insert_at(rest, index, widget)})
      end
    end
  end

  @doc "The id of the first panel a widget is on."
  def of(widget), do: Enum.find_value(all(), &(widget in &1["widgets"] && &1["id"]))

  @doc "Hides a widget on a panel, or shows it again."
  def hide(id, widget, hidden?) do
    with {:ok, panel} <- get(id) do
      put(panel["id"], %{"hidden" => if(hidden?, do: Enum.uniq([widget | panel["hidden"]]), else: List.delete(panel["hidden"], widget))})
    end
  end

  @doc "Forgets a widget that was removed, on every panel."
  def forget(name) do
    panels = stored()
    if Enum.any?(panels, &(name in &1["widgets"] or name in &1["hidden"])), do: write!(Enum.map(panels, &drop(&1, name)))
    :ok
  end

  defp drop(panel, name),
    do: %{
      panel
      | "widgets" => List.delete(panel["widgets"], name),
        "hidden" => List.delete(panel["hidden"], name),
        "sizes" => Map.delete(panel["sizes"], name)
    }

  defp find(panels, nil), do: {:ok, hd(panels)}

  defp find(panels, id) do
    case Enum.find(panels, &(&1["id"] == id)) do
      nil -> {:error, "There's no panel called #{inspect(id)}."}
      panel -> {:ok, panel}
    end
  end

  # What's in the file, made whole: always one panel at least.
  defp stored do
    panels =
      with {:ok, body} <- File.read(path()), {:ok, %{} = file} <- JSON.decode(body) do
        case file do
          %{"panels" => list} when is_list(list) -> list |> Enum.filter(&is_map/1) |> Enum.map(&clean/1) |> Enum.uniq_by(& &1["id"])
          # Before panels had names: one panel, its order the widgets'.
          %{} -> [clean(Map.merge(@first, %{"widgets" => file["order"], "sizes" => file["sizes"], "hidden" => file["hidden"]}))]
        end
      else
        _ -> []
      end

    panels = Enum.reject(panels, &(&1["id"] == ""))
    if panels == [], do: [@first], else: panels
  end

  defp clean(p) do
    %{
      "id" => if(is_binary(p["id"]), do: slug(p["id"]), else: ""),
      "name" => if(is_binary(p["name"]) and String.trim(p["name"]) != "", do: String.trim(p["name"]), else: "Panel"),
      "widgets" => p["widgets"] |> strings() |> Enum.uniq(),
      "sizes" => for({name, size} <- if(is_map(p["sizes"]), do: p["sizes"], else: %{}), size in @sizes, into: %{}, do: {name, size}),
      "hidden" => strings(p["hidden"])
    }
  end

  defp named(name) when is_binary(name) do
    name = name |> String.trim() |> String.replace(~r/\s+/, " ")

    cond do
      name == "" -> {:error, "A panel needs a name."}
      String.length(name) > 40 -> {:error, "Keep a panel's name under 40 characters."}
      true -> {:ok, name}
    end
  end

  defp named(_), do: {:error, "A panel needs a name."}

  defp slug(text) do
    slug = text |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-") |> String.trim("-") |> String.slice(0, 40) |> String.trim("-")
    if slug == "", do: "panel", else: slug
  end

  defp names(change, key, now, on) do
    case Map.fetch(change, key) do
      :error ->
        {:ok, now}

      {:ok, list} when is_list(list) ->
        case Enum.find(list, &(not is_binary(&1) or not MapSet.member?(on, &1))) do
          nil -> {:ok, list}
          bad -> {:error, "There's no widget called #{inspect(bad)} on this panel."}
        end

      _ ->
        {:error, "#{key} should be a list of widget names."}
    end
  end

  defp sizes(nil, now, _), do: {:ok, now}

  defp sizes(%{} = given, now, on) do
    Enum.reduce_while(given, {:ok, now}, fn {name, size}, {:ok, acc} ->
      cond do
        not MapSet.member?(on, name) -> {:halt, {:error, "There's no widget called #{inspect(name)} on this panel."}}
        size not in @sizes -> {:halt, {:error, "A size is one of: #{Enum.join(@sizes, ", ")}."}}
        true -> {:cont, {:ok, Map.put(acc, name, size)}}
      end
    end)
  end

  defp sizes(_, _, _), do: {:error, "sizes should map widget names to sizes."}

  defp strings(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp strings(_), do: []

  defp write!(panels) do
    File.mkdir_p!(WhittleAssistant.home())
    draft = path() <> ".#{System.unique_integer([:positive])}"
    File.write!(draft, JSON.encode!(%{"panels" => panels}))
    File.chmod!(draft, 0o600)
    File.rename!(draft, path())
  end
end
