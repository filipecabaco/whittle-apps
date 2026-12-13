import Config

config :ex_tauri,
  app_name: "Whittle Assistant",
  window_title: "Whittle Assistant",
  host: "127.0.0.1",
  # The window's port in `mix ex_tauri.dev`. A built app picks a free one each launch.
  # Not 4749: that one is shared with `whittle-assistant serve` and Raycast.
  port: 4750,
  version: "2.5.1",
  release_name: "whittle_assistant_app",
  packager: :ampoule,
  # Not Phoenix: no PHX_* variables, and the dev window runs the app with mix.
  sidecar_env: [],
  dev_command: ~w(mix run --no-halt),
  width: 1280,
  height: 820
