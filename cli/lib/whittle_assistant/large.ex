defmodule WhittleAssistant.Large do
  @moduledoc """
  Whittle's large model, through `whittle acp`, one of Whittle's public
  interfaces. Each call starts `whittle acp`, opens a session in a folder of its
  own with no files in it, sends one prompt with `/large`, and closes it. ACP
  stops when its input ends, so nothing is left running. The large model gets
  the prompt's words and nothing else: this client offers it no files, no
  terminal and no tools, and turns down anything it asks for.

  Whittle starts the large model's engine when it's wanted and stops it after an
  hour unused. The first answer can take a while.

  Tests swap it for a fake with `config :whittle_assistant, :large`.
  """

  alias WhittleAssistant.Whittle

  @timeout 300_000

  @doc """
  The large model's answer to `prompt`: `{:ok, text}` or `{:error, why}`.
  Also gives the small models Whittle has, as ACP lists them, to `on_models`.
  """
  def ask(prompt, opts \\ []), do: impl().(:ask, {prompt, opts})

  @doc """
  The small models a request could go to, as ACP lists them: `[%{name, about, hint}]`,
  where `hint` is a request it takes. Asks no model.
  """
  def models, do: impl().(:models, nil)

  # Tests swap these for a fake: a function of (:ask, {prompt, opts}) and (:models, nil).
  defp impl, do: Application.get_env(:whittle_assistant, :large, &real/2)

  defp real(:ask, {prompt, opts}), do: acp(prompt, opts)

  defp real(:models, nil) do
    case session(nil, []) do
      {:ok, %{models: models}} -> {:ok, models}
      error -> error
    end
  end

  defp acp(prompt, _opts) do
    case session(prompt, []) do
      {:ok, %{text: ""}} -> {:error, "The large model didn't answer."}
      {:ok, %{text: text}} -> {:ok, String.trim(text)}
      error -> error
    end
  end

  # One session: initialize, open it, maybe send the prompt, then close.
  defp session(prompt, _opts) do
    with bin when is_binary(bin) <- Whittle.program() || {:error, "Whittle isn't installed."} do
      folder = Path.join(WhittleAssistant.home(), "large")
      File.mkdir_p!(folder)
      Process.delete({__MODULE__, :buffer})
      Process.delete({__MODULE__, :partial})

      port =
        Port.open({:spawn_executable, bin}, [
          :binary,
          :exit_status,
          :use_stdio,
          args: ["acp"],
          cd: folder,
          env: [{~c"PWD", String.to_charlist(folder)}]
        ])

      deadline = System.monotonic_time(:millisecond) + @timeout
      state = %{models: [], text: ""}

      try do
        send_msg(port, 1, "initialize", %{"protocolVersion" => 1, "clientCapabilities" => %{}})

        with {:ok, _, state} <- await(port, 1, deadline, state),
             :ok <- send_msg(port, 2, "session/new", %{"cwd" => folder, "mcpServers" => []}),
             {:ok, %{"sessionId" => id}, state} <- await(port, 2, deadline, state) do
          if prompt do
            send_msg(port, 3, "session/prompt", %{"sessionId" => id, "prompt" => [%{"type" => "text", "text" => "/large " <> prompt}]})

            with {:ok, _, state} <- await(port, 3, deadline, state), do: {:ok, state}
          else
            # The models are listed right after the session opens.
            {:ok, wait_models(port, state, deadline)}
          end
        else
          {:error, _} = error -> error
          _ -> {:error, "Whittle's ACP didn't open a session."}
        end
      after
        Port.close(port)
      end
    end
  end

  defp send_msg(port, id, method, params) do
    Port.command(port, JSON.encode!(%{"jsonrpc" => "2.0", "id" => id, "method" => method, "params" => params}) <> "\n")
    :ok
  end

  # Reads messages until the reply to `id`, keeping what the session says on the way.
  defp await(port, id, deadline, state) do
    case next(port, deadline) do
      {:ok, %{"id" => ^id, "result" => result}} -> {:ok, result, state}
      {:ok, %{"id" => ^id, "error" => error}} -> {:error, "Whittle said: #{error["message"] || inspect(error)}"}
      {:ok, msg} -> await(port, id, deadline, handle(port, msg, state))
      error -> error
    end
  end

  defp wait_models(port, %{models: []} = state, deadline) do
    case next(port, min(deadline, System.monotonic_time(:millisecond) + 5_000)) do
      {:ok, msg} -> wait_models(port, handle(port, msg, state), deadline)
      _ -> state
    end
  end

  defp wait_models(_, state, _), do: state

  defp handle(_port, %{"method" => "session/update", "params" => %{"update" => update}}, state) do
    case update do
      %{"sessionUpdate" => "agent_message_chunk", "content" => %{"type" => "text", "text" => text}} ->
        %{state | text: state.text <> text}

      %{"availableCommands" => commands} when is_list(commands) ->
        %{state | models: Enum.map(commands, &%{name: &1["name"], about: &1["description"], hint: get_in(&1, ["input", "hint"])})}

      _ ->
        state
    end
  end

  # It asks for nothing this client offers; anything it does ask is turned down.
  defp handle(port, %{"id" => id, "method" => _}, state) do
    Port.command(port, JSON.encode!(%{"jsonrpc" => "2.0", "id" => id, "result" => %{"outcome" => %{"outcome" => "cancelled"}}}) <> "\n")
    state
  end

  defp handle(_, _, state), do: state

  # The next message, one JSON object per line.
  defp next(port, deadline) do
    case Process.get({__MODULE__, :buffer}, []) do
      [msg | rest] ->
        Process.put({__MODULE__, :buffer}, rest)
        {:ok, msg}

      [] ->
        wait = max(deadline - System.monotonic_time(:millisecond), 0)

        receive do
          {^port, {:data, data}} ->
            Process.put({__MODULE__, :buffer}, lines(data))
            next(port, deadline)

          {^port, {:exit_status, _}} ->
            {:error, "Whittle's ACP stopped."}
        after
          wait -> {:error, "The large model took longer than #{div(@timeout, 60_000)} minutes, so it was stopped."}
        end
    end
  end

  # Data comes in pieces; a line is whole once its newline has come.
  defp lines(data) do
    pending = Process.get({__MODULE__, :partial}, "") <> data
    parts = String.split(pending, "\n")
    {whole, [rest]} = Enum.split(parts, -1)
    Process.put({__MODULE__, :partial}, rest)

    for line <- whole, line != "", {:ok, msg} <- [JSON.decode(line)], do: msg
  end
end
