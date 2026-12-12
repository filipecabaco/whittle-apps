defmodule WhittleApps do
  @moduledoc """
  whittle-apps: the apps built on Whittle, behind one command. Micro apps
  (`WhittleApps.Apps`) and the Raycast extension, installed by the same
  installer and kept in the same folder.
  """

  @install "curl -fsSL https://filipecabaco.github.io/whittle-apps/install.sh | sh"

  @doc "The line that installs or updates everything."
  def install, do: @install

  @doc "Where whittle-apps keeps everything: `~/.local/share/whittle-apps`, or `WHITTLE_APPS_HOME`."
  def home, do: System.get_env("WHITTLE_APPS_HOME") || Path.expand("~/.local/share/whittle-apps")

  @doc "Where the installer puts the Raycast extension."
  def raycast, do: Path.join(home(), "raycast")

  @doc "The Raycast extension's version, if it's installed: `{:ok, version}` or `:error`."
  def raycast_version do
    with {:ok, body} <- File.read(Path.join(raycast(), "package.json")),
         {:ok, %{} = package} <- JSON.decode(body) do
      {:ok, package["version"] || "installed"}
    else
      _ -> :error
    end
  end

  @doc """
  The link that has Raycast import the extension's folder. Raycast asks first.
  The folder part of it isn't documented by Raycast, so it may stop working.
  """
  def import_link(folder \\ raycast()) do
    context = JSON.encode!(%{"path" => folder, "showOnboarding" => false})
    "raycast://extensions/raycast/developer/import-extension?launchContext=" <> URI.encode(context, &URI.char_unreserved?/1)
  end
end
