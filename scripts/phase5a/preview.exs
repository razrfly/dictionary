for file <- ~w(offline fresh panel queue page), do: Code.require_file("#{file}.ex", __DIR__)
if Mix.env() == :prod, do: raise("Private fixtures require dev or test")
{:ok, _} = Application.ensure_all_started(:bandit)
alias DevilsDictionary.PrivatePanel

packet =
  case System.argv() do
    ["--fresh"] -> PrivatePanel.Fresh.start!()
    ["--offline"] -> PrivatePanel.Offline.start!()
    [] -> PrivatePanel.packet()
    _ -> raise "expected --fresh, --offline or no arguments"
  end

{:ok, queue} = PrivatePanel.Queue.start_link(packet: packet)

{:ok, _} =
  Bandit.start_link(
    plug: {DevilsDictionary.PrivatePanel.Page, queue},
    ip: {127, 0, 0, 1},
    port: 4585
  )

IO.puts("http://127.0.0.1:4585/nepotism")
Process.sleep(:infinity)
