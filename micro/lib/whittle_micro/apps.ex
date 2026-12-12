defmodule WhittleMicro.Apps do
  @moduledoc """
  Micro apps: each is a small JSON file that says which Whittle model it asks,
  and which of three tested building blocks shows it.

  - `board`: runs the request it was made from, and again every so often, such
    as "which docker containers are running". For models that run commands.
  - `ask`: a field; what's typed goes to the model, such as a timezone or an
    emoji model.
  - `paste`: a box for text and a question about it, for models that read
    text, such as the leak guard or jq.

  Making one writes no code. Whittle decides which model takes the request
  (`whittle run --why --json`), and the model's kind decides the block. A board
  asks its model once while it's made, and its page is designed from the answer
  (`WhittleMicro.Design`); `plain: true` keeps the block's own look.
  """

  alias WhittleMicro.{Design, Kit, Whittle}

  @blocks ~w(board ask paste)
  @name ~r/^[a-z0-9][a-z0-9-]{0,39}$/
  @input 2_000
  @text 200_000

  def blocks, do: @blocks

  @doc "Where apps are kept: `~/.local/share/whittle-apps/micro`, or `WHITTLE_MICRO_HOME`."
  def home, do: System.get_env("WHITTLE_MICRO_HOME") || Path.expand("~/.local/share/whittle-apps/micro")

  @doc """
  Makes an app from a request. Options: `:name`, `:as` (a block), `:every`
  (seconds between a board's runs), `:title`, `:view`, a tree of the kit's
  components to show it with, and `:plain`, to keep the block's own look
  rather than design one from a board's first answer.
  """
  def make(request, opts \\ []) do
    request = request |> to_string() |> String.trim()

    with :ok <- given(request),
         {:ok, name} <- name(opts[:name] || slug(request)),
         :ok <- free(name),
         :ok <- if(opts[:view], do: Kit.check(opts[:view]), else: :ok),
         {:ok, model} <- picked(request, opts[:model]),
         {:ok, kind} <- kind(model),
         {:ok, block} <- block(opts[:as], kind) do
      app = %{
        "name" => name,
        "title" => opts[:title] || sentence(request),
        "request" => request,
        "model" => model,
        "kind" => kind,
        "block" => block,
        "every" => if(block == "board", do: max(opts[:every] || 30, 5)),
        "made" => Date.to_iso8601(Date.utc_today())
      }

      app = if opts[:view], do: Map.put(app, "view", opts[:view]), else: designed(app, opts[:plain])
      File.mkdir_p!(home())
      write!(path(name), JSON.encode!(app))
      {:ok, app}
    end
  end

  @doc "Designs a board's page again, from what its model answers now."
  def design(name) do
    with {:ok, app} <- get(name) do
      app = designed(Map.delete(app, "designed"), false)
      write!(path(app["name"]), JSON.encode!(app))
      {:ok, app}
    end
  end

  # A board asks once, as its page would, and its page is designed from the
  # answer, with "designed" saying what it shows. Nothing changes: without
  # --yes, Whittle only says what it would do. Otherwise, the block's own look.
  defp designed(%{"block" => "board"} = app, plain) when plain != true do
    with {:ok, answer} <- run(app), {view, about} <- Design.board(app, answer) do
      Map.merge(app, %{"view" => view, "designed" => about})
    else
      _ -> Map.put(app, "view", Kit.view(app["block"], app))
    end
  end

  defp designed(app, _), do: Map.put(app, "view", Kit.view(app["block"], app))

  @doc "Gives an app a new look: a tree of the kit's components, checked first."
  def put_view(name, view) do
    with {:ok, app} <- get(name), :ok <- Kit.check(view) do
      app = Map.put(app, "view", view)
      write!(path(app["name"]), JSON.encode!(app))
      {:ok, app}
    end
  end

  def list do
    home()
    |> Path.join("*.json")
    |> Path.wildcard()
    |> Enum.flat_map(fn file -> with {:ok, app} <- read(file), do: [app], else: (_ -> []) end)
    |> Enum.sort_by(& &1["name"])
  end

  def get(name) do
    with {:ok, name} <- name(name),
         {:ok, app} <- read(path(name)),
         do: {:ok, app},
         else: (_ -> {:error, "There's no app called #{name}. See them all: whittle-micro list"})
  end

  def remove(name) do
    with {:ok, app} <- get(name) do
      File.rm!(path(app["name"]))
      {:ok, app}
    end
  end

  @doc """
  Runs an app once, with what the page sent: `"input"` (what was typed),
  `"text"` (what was pasted), `"settle"` (what an earlier answer settled, such
  as which container) and `"yes"` (someone agreed to a change).
  """
  def run(app, params \\ %{}) do
    with {:ok, request} <- request(app, params), {:ok, settle} <- settle(params["settle"]) do
      args = ["run", "--json", "--model", app["model"]] ++ settle ++ if(params["yes"] == true, do: ["--yes"], else: [])

      case app["block"] do
        "paste" -> pasted(args, request, params["text"])
        _ -> Whittle.run(args ++ ["--", request])
      end
    end
  end

  # A board always asks what it was made from. The others ask what was typed.
  defp request(%{"block" => "board", "request" => request}, _), do: {:ok, request}
  defp request(%{"block" => "paste", "request" => request}, params), do: typed(params["input"], request)
  defp request(_, params), do: typed(params["input"], nil)

  defp typed(input, default) do
    case String.trim(to_string(input || "")) do
      "" when is_binary(default) -> {:ok, default}
      "" -> {:error, "Type something first."}
      text when byte_size(text) > @input -> {:error, "That's too long. Keep it under #{@input} characters."}
      text -> {:ok, text}
    end
  end

  # Only what a command's answer said, each as --name=VALUE, so nothing in it is taken as another option.
  defp settle(nil), do: {:ok, []}

  defp settle(%{} = given) do
    args =
      for key <- ~w(command target repo), value = given[key], is_binary(value) and value != "", do: "--#{key}=#{value}"

    case given["count"] do
      nil -> {:ok, args}
      n when is_integer(n) and n > 0 -> {:ok, args ++ ["--count", Integer.to_string(n)]}
      _ -> {:error, "That count isn't a number."}
    end
  end

  defp settle(_), do: {:error, "That isn't something Whittle said."}

  # Pasted text goes to Whittle as a file in a folder of its own, which is all it can read.
  defp pasted(args, question, text) do
    text = to_string(text || "")

    cond do
      String.trim(text) == "" ->
        {:error, "Paste some text first."}

      byte_size(text) > @text ->
        {:error, "That's too long. Paste a smaller piece."}

      true ->
        folder = Path.join([home(), "tmp", Base.url_encode64(:crypto.strong_rand_bytes(9))])
        File.mkdir_p!(folder)

        try do
          File.write!(Path.join(folder, "pasted.txt"), text)
          Whittle.run(args ++ ["--file", "pasted.txt", "--", question], folder: folder)
        after
          File.rm_rf(folder)
        end
    end
  end

  defp given(""), do: {:error, ~s(Say what the app is for, such as: whittle-micro make "which docker containers are running")}
  defp given(text) when byte_size(text) > @input, do: {:error, "That's too long for an app. Keep it under #{@input} characters."}
  defp given(_), do: :ok

  defp name(name) do
    if is_binary(name) and name =~ @name,
      do: {:ok, name},
      else: {:error, "A name is lowercase letters, numbers and dashes, such as docker-board."}
  end

  defp free(name) do
    if File.exists?(path(name)),
      do:
        {:error,
         "There's already an app called #{name}. Give this one another with --name, or remove that one: whittle-micro remove #{name}"},
      else: :ok
  end

  # What Whittle would do with it, as it would decide for any request.
  defp picked(_, model) when is_binary(model), do: {:ok, model}

  defp picked(request, nil) do
    case Whittle.run(["run", "--why", "--json", "--", request]) do
      {:ok, %{"model" => model}} when is_binary(model) ->
        {:ok, model}

      {:ok, %{"why" => why}} ->
        {:error,
         "No model on this Mac takes that. Whittle says: #{why}\nA micro app is built on a model that does. Ask it with whittle run, then teach or start one with whittle retro."}

      {:ok, _} ->
        {:error, "Whittle didn't say which model takes that."}

      error ->
        error
    end
  end

  defp kind(model) do
    case Whittle.run(["list", "--json"]) do
      {:ok, models} when is_list(models) ->
        case Enum.find(models, &(&1["name"] == model)) do
          %{"draft" => true} -> {:error, "#{model} is still being built, so it can't answer yet."}
          %{"kind" => kind} -> {:ok, kind}
          _ -> {:error, "There's no model called #{model}. See them all: whittle list"}
        end

      {:ok, _} ->
        {:error, "Whittle didn't list its models."}

      error ->
        error
    end
  end

  defp block(nil, "cli"), do: {:ok, "board"}
  defp block(nil, "tool"), do: {:ok, "paste"}
  defp block(nil, _), do: {:ok, "ask"}
  defp block(as, _) when as in @blocks, do: {:ok, as}
  defp block(as, _), do: {:error, "#{as} isn't a block. It's one of: #{Enum.join(@blocks, ", ")}"}

  @small ~w(a an the my me i is are of for to in on and or that what which show shows tell me please app)

  # A name from the request's first few words that say something.
  defp slug(request) do
    words =
      request
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, " ")
      |> String.split()

    case Enum.reject(words, &(&1 in @small)) do
      [] -> Enum.take(words, 3)
      meaningful -> Enum.take(meaningful, 3)
    end
    |> Enum.join("-")
    |> String.slice(0, 40)
    |> String.trim("-")
    |> case do
      "" -> "app"
      slug -> slug
    end
  end

  defp sentence(request) do
    {first, rest} = String.split_at(request, 1)
    String.slice(String.upcase(first) <> rest, 0, 80)
  end

  defp path(name), do: Path.join(home(), name <> ".json")

  defp read(file) do
    with {:ok, body} <- File.read(file), {:ok, %{"name" => _, "block" => block} = app} when block in @blocks <- JSON.decode(body) do
      # An app made before views, or one whose view was edited by hand into something the kit can't draw, gets its block's.
      case app["view"] && Kit.check(app["view"]) do
        :ok -> {:ok, app}
        _ -> {:ok, Map.put(app, "view", Kit.view(block, app))}
      end
    else
      _ -> :error
    end
  end

  # Written whole or not at all, readable only by this user.
  defp write!(file, body) do
    draft = file <> ".#{System.unique_integer([:positive])}"
    File.write!(draft, body)
    File.chmod!(draft, 0o600)
    File.rename!(draft, file)
  end
end
