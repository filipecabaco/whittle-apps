defmodule WhittleAssistant.HomeTest do
  use ExUnit.Case, async: false

  alias WhittleAssistant.Widgets

  setup do
    home = System.get_env("WHITTLE_ASSISTANT_HOME")

    on_exit(fn ->
      System.delete_env("WHITTLE_WIDGETS_HOME")
      System.put_env("WHITTLE_ASSISTANT_HOME", home)
    end)
  end

  test "everything is in one folder: the extension in raycast, widgets in widgets" do
    System.put_env("WHITTLE_ASSISTANT_HOME", "/tmp/wa")
    System.delete_env("WHITTLE_WIDGETS_HOME")

    assert WhittleAssistant.raycast() == "/tmp/wa/raycast"
    assert Widgets.home() == "/tmp/wa/widgets"
  end

  test "WHITTLE_WIDGETS_HOME picks where widgets are" do
    System.put_env("WHITTLE_WIDGETS_HOME", "/tmp/elsewhere")
    assert Widgets.home() == "/tmp/elsewhere"
  end

  test "the Raycast link carries the folder, spaces and accents included, and decodes to it" do
    link = WhittleAssistant.import_link("/Users/Zoë Ann/raycast")

    assert "raycast://extensions/raycast/developer/import-extension?launchContext=" <> context = link
    refute context =~ " "
    assert JSON.decode!(URI.decode(context)) == %{"path" => "/Users/Zoë Ann/raycast", "showOnboarding" => false}
  end

  test "the extension's version comes from its package.json, and none without one" do
    home = Path.join(System.tmp_dir!(), "wa-#{System.unique_integer([:positive])}")
    System.put_env("WHITTLE_ASSISTANT_HOME", home)
    assert WhittleAssistant.raycast_version() == :error

    File.mkdir_p!(WhittleAssistant.raycast())
    File.write!(Path.join(WhittleAssistant.raycast(), "package.json"), ~s({"name":"whittle","version":"1.2.0"}))
    assert WhittleAssistant.raycast_version() == {:ok, "1.2.0"}

    File.rm_rf!(home)
  end
end
