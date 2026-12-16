# Regression check for the pilot's --no-start entry point. No service or model.
:test = Mix.env()

for file <- ~w(../phase5a/offline ../phase5a/panel pilot runner window),
    do: Code.require_file(file <> ".ex", __DIR__)

{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
nil = Process.whereis(Req.FinchSupervisor)
:ok = DevilsDictionary.PrivatePilot.Window.start_http!()
pid = Process.whereis(Req.FinchSupervisor)
true = Process.alive?(pid)
:ok = DevilsDictionary.PrivatePilot.Window.start_http!()
^pid = Process.whereis(Req.FinchSupervisor)
IO.puts("Cold start and repeated HTTP initialization passed")
