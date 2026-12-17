for f <-
      ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner phase4b/cohort phase4b/window phase4b/worker phase4b/journal phase4b/ratings phase4b/browser),
    do: Code.require_file("../#{f}.ex", __DIR__)

alias DevilsDictionary.{Repo, PrivatePilot.Journal}
:test = Mix.env()
"p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
5434 = Repo.config()[:port]
Logger.configure(level: :warning)
for app <- [:ecto_sql, :postgrex], do: Application.ensure_all_started(app)

for {name, db} <- [
      {Repo, "devils_dictionary_testp4b1prep"},
      {Corpus, "devils_dictionary_v2"},
      {PilotNews, "devils_dictionary_testp5fresh25"}
    ] do
  {:ok, _} =
    Repo.start_link(
      name: name,
      database: db,
      hostname: "127.0.0.1",
      port: 5434,
      pool: DBConnection.ConnectionPool,
      pool_size: 3,
      parameters: [default_transaction_read_only: "on"]
    )

  prev = Repo.put_dynamic_repo(name)

  [[^db, "7693849764459364596", "on"]] =
    Repo.query!(
      "select current_database(),system_identifier::text,current_setting('transaction_read_only') from pg_control_system()"
    ).rows

  Repo.put_dynamic_repo(prev)
end

case System.argv() do
  [] ->
    {:ok, _} = Application.ensure_all_started(:bandit)

    opts = %{
      secret: :crypto.strong_rand_bytes(32),
      dir: Path.expand("../../private/owner-ratings-336")
    }

    {:ok, _} =
      Bandit.start_link(
        plug: {DevilsDictionary.PrivatePilot.Browser, opts},
        ip: {127, 0, 0, 1},
        port: 4596
      )

    Process.sleep(:infinity)

  ["--check"] ->
    for r <- Journal.board(), v <- if(r.state == "done", do: ["v25", "v24"], else: ["v24"]) do
      p = Journal.page(r.word, v)
      IO.inspect({r.word, v, p.exact, length(p.ids), map_size(p.items)})
    end

    IO.inspect(Journal.seat_stats())
end
