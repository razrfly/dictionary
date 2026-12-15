for file <- ~w(panel queue page), do: Code.require_file("#{file}.ex", __DIR__)
if Mix.env() == :prod, do: raise("Private fixtures require dev or test")
{:ok, _} = Application.ensure_all_started(:bandit)
{:ok, queue} = DevilsDictionary.PrivatePanel.Queue.start_link([])
password = Base.url_encode64(:crypto.strong_rand_bytes(18))

{:ok, _} =
  Bandit.start_link(
    plug: {DevilsDictionary.PrivatePanel.Page, {queue, password}},
    ip: {127, 0, 0, 1},
    port: 4585
  )

IO.puts("http://127.0.0.1:4585/nepotism  user staff  password #{password}")
Process.sleep(:infinity)
