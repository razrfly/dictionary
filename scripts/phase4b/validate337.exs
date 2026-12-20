for f <- ~w(offline337.ex challenges337.ex), do: Code.require_file(f, __DIR__)
IO.puts(Jason.encode!(DevilsDictionary.PrivatePilot.Challenges337.run()))
