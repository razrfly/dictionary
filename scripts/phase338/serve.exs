for path <- ~w(phase4b/offline337 phase338/packet phase338/flow phase338/reader),
    do: Code.require_file("../#{path}.ex", __DIR__)

alias DevilsDictionary.Preview338.{Flow, Reader}
alias DevilsDictionary.Repo
:test = Mix.env()
"p338page" = System.fetch_env!("MIX_TEST_PARTITION")
5434 = Repo.config()[:port]
Logger.configure(level: :warning)
Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)

[["devils_dictionary_testp338page", "7693849764459364596"]] =
  Repo.query!("SELECT current_database(),system_identifier::text FROM pg_control_system()").rows

[[0]] =
  Repo.query!(
    "SELECT count(*) FROM curation_configurations WHERE editor_enabled_version_id IS NOT NULL"
  ).rows

Flow.install!()
{:ok, _} = Application.ensure_all_started(:bandit)
stop = "/Volumes/LLM Models/dictionary/private/STOP-338"
Application.put_env(:devils_dictionary, :fixture338_stop, stop)
parent = self()

{:ok, _} =
  Bandit.start_link(
    plug: {Reader, %{worker: parent, order: Enum.shuffle([0, 1, 2]), stop: stop}},
    ip: {127, 0, 0, 1},
    port: 4611
  )

loop = fn loop ->
  receive do
    :drain -> unless File.exists?(stop), do: Oban.drain_queue(queue: :curation, with_safety: true)
  end

  loop.(loop)
end

loop.(loop)
