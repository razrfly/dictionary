for f <-
      ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner phase4b/cohort phase4b/window phase4b/worker phase4b/journal phase4b/ratings phase4b/browser),
    do: Code.require_file("../#{f}.ex", __DIR__)

archive =
  Enum.take(System.argv(), 1) in [
    ["--cohort"],
    ["--v8"],
    ["--v7"],
    ["--v6"],
    ["--v5"],
    ["--v3"],
    ["--v4"],
    ["--v8-cache"]
  ]

if archive do
  Application.put_env(:devils_dictionary, :pilot336, true)
  for f <- ~w(decision.ex stage336.ex), do: Code.require_file(f, __DIR__)
end

alias DevilsDictionary.{Repo, PrivatePilot.Journal}
:test = Mix.env()
"p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
5434 = Repo.config()[:port]
Logger.configure(level: :warning)
for app <- [:ecto_sql, :postgrex], do: Application.ensure_all_started(app)

for {name, db} <- [
      {Repo, "devils_dictionary_testp4b1prep"},
      {Corpus, "devils_dictionary_v2"},
      {PilotNews,
       if(archive, do: "devils_dictionary_testp336fresh", else: "devils_dictionary_testp5fresh25")}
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
  ["--v8-cache", w] ->
    DevilsDictionary.PrivatePilot.Stage336.cache!(w)

  ["--v8-cache"] ->
    DevilsDictionary.PrivatePilot.Stage336.cache!()

  [mode] when mode in ~w(--cohort --v3 --v4 --v5 --v6 --v7 --v8) ->
    {port, version} =
      Map.fetch!(
        %{
          "--cohort" => {4604, "pilot-v8"},
          "--v8" => {4603, "pilot-v8"},
          "--v7" => {4602, "pilot-v7"},
          "--v6" => {4601, "pilot-v6"},
          "--v5" => {4600, "pilot-v5"},
          "--v4" => {4599, "pilot-v4"},
          "--v3" => {4598, "pilot-v3"}
        },
        mode
      )

    {:ok, _} = Application.ensure_all_started(:bandit)

    opts = %{
      secret: :crypto.strong_rand_bytes(32),
      dir: Path.expand("../../private/ratings-336"),
      port: port,
      store: DevilsDictionary.PrivatePilot.Stage336
    }

    seconds =
      if mode == "--cohort",
        do: 86400,
        else:
          Journal.refresh(opts.store.page("nepotism", version).items, DateTime.utc_now()) || 86400

    {:ok, _} =
      Bandit.start_link(
        plug: {DevilsDictionary.PrivatePilot.Browser, opts},
        ip: {127, 0, 0, 1},
        port: port
      )

    Process.sleep(1000 * min(seconds, 86400))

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
