# No test reaches Whittle's large model: unless a test gives it a fake, there isn't one.
Application.put_env(:whittle_apps, :large, fn _, _ -> {:error, "There's no large model in tests."} end)

ExUnit.start()
