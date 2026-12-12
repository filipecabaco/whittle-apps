defmodule WhittleApps.HomeTest do
  use ExUnit.Case, async: false

  alias WhittleApps.Apps

  setup do
    on_exit(fn -> Enum.each(~w(WHITTLE_APPS_HOME WHITTLE_MICRO_HOME), &System.delete_env/1) end)
  end

  test "everything is in one folder: the extension in raycast, micro apps in micro" do
    System.put_env("WHITTLE_APPS_HOME", "/tmp/wa")
    System.delete_env("WHITTLE_MICRO_HOME")

    assert WhittleApps.raycast() == "/tmp/wa/raycast"
    assert Apps.home() == "/tmp/wa/micro"
  end

  test "WHITTLE_MICRO_HOME still picks where micro apps are" do
    System.put_env("WHITTLE_MICRO_HOME", "/tmp/elsewhere")
    assert Apps.home() == "/tmp/elsewhere"
  end

  test "the Raycast link carries the folder, spaces and accents included, and decodes to it" do
    link = WhittleApps.import_link("/Users/Zoë Ann/raycast")

    assert "raycast://extensions/raycast/developer/import-extension?launchContext=" <> context = link
    refute context =~ " "
    assert JSON.decode!(URI.decode(context)) == %{"path" => "/Users/Zoë Ann/raycast", "showOnboarding" => false}
  end

  test "the extension's version comes from its package.json, and none without one" do
    home = Path.join(System.tmp_dir!(), "wa-#{System.unique_integer([:positive])}")
    System.put_env("WHITTLE_APPS_HOME", home)
    assert WhittleApps.raycast_version() == :error

    File.mkdir_p!(WhittleApps.raycast())
    File.write!(Path.join(WhittleApps.raycast(), "package.json"), ~s({"name":"whittle","version":"1.2.0"}))
    assert WhittleApps.raycast_version() == {:ok, "1.2.0"}

    File.rm_rf!(home)
  end
end
