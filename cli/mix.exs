defmodule WhittleAssistant.MixProject do
  use Mix.Project

  def project do
    [
      app: :whittle_assistant,
      # CI sets it for each release from main; built here, it is 0.1.0.
      version: System.get_env("WHITTLE_ASSISTANT_RELEASE", "0.1.0"),
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: [{:bandit, "~> 1.5"}],
      releases: [whittle_assistant: [include_executables_for: [:unix]]]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
