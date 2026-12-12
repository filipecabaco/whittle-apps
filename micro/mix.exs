defmodule WhittleMicro.MixProject do
  use Mix.Project

  def project do
    [
      app: :whittle_micro,
      # CI sets it for each release from main; built here, it is 0.1.0.
      version: System.get_env("WHITTLE_MICRO_VERSION", "0.1.0"),
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: [{:bandit, "~> 1.5"}],
      releases: [whittle_micro: [include_executables_for: [:unix]]]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
