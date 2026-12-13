# Nothing a test writes lands in the real folder.
System.put_env("WHITTLE_ASSISTANT_HOME", Path.join(System.tmp_dir!(), "whittle-assistant-tests-#{System.unique_integer([:positive])}"))

# No test reaches Whittle's large model: unless a test gives it a fake, there isn't one.
Application.put_env(:whittle_assistant, :large, fn _, _ -> {:error, "There's no large model in tests."} end)

ExUnit.start()
