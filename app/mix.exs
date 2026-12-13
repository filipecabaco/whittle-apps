defmodule WhittleAssistantApp.MixProject do
  use Mix.Project

  def project do
    [
      app: :whittle_assistant_app,
      # CI can set it for a release; built here, it is 0.1.0.
      version: System.get_env("WHITTLE_ASSISTANT_RELEASE", "0.1.0"),
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # The sidecar the window starts. Ampoule packs it (config :ex_tauri, :packager).
      releases: [whittle_assistant_app: [steps: [:assemble]]]
    ]
  end

  def application do
    [mod: {WhittleAssistantApp, []}, extra_applications: [:logger]]
  end

  defp deps do
    [
      {:whittle_assistant, path: "../cli"},
      {:ex_tauri, "~> 0.7.3"}
    ]
  end
end
