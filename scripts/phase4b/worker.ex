defmodule DevilsDictionary.PrivatePilot.Worker do
  @moduledoc """
  Private V25 refresh queue. Only receipts and hashes persist here.
  Separate calls can recheck every word cheaply, then drain admitted work.
  Never replay a claim or treat a failed run as fresh.
  """
  alias DevilsDictionary.{Repo, PrivatePilot}
  alias DevilsDictionary.PrivatePilot.{Cohort, Runner, Window}
  alias DevilsDictionary.Curation.{Digest, Runtime}

  @policy "private-v25.1"
  @lock 48_251_025
  @stop "/Volumes/LLM Models/dictionary/private/STOP-V25"
  def stopped?, do: File.exists?(@stop)

  def install! do
    :test = Mix.env()

    if System.get_env("MIX_TEST_PARTITION") == "p4b1prep" do
      [["devils_dictionary_testp4b1prep", "7693849764459364596", "on"]] =
        Repo.query!(
          "select current_database(), system_identifier::text,current_setting('synchronous_commit') from pg_control_system()"
        ).rows
    end

    Repo.query!("""
    CREATE TABLE IF NOT EXISTS private_v25_jobs (
      fingerprint text PRIMARY KEY, word text NOT NULL, state text NOT NULL,
      live boolean NOT NULL DEFAULT true, panel text, created_at timestamptz NOT NULL DEFAULT now(),
      checked_at timestamptz NOT NULL DEFAULT now(), due_at timestamptz NOT NULL DEFAULT now(),
      failure text, UNIQUE(panel))
    """)

    Repo.query!(
      "CREATE UNIQUE INDEX IF NOT EXISTS v25_live_word ON private_v25_jobs(word) WHERE live"
    )
  end

  def version, do: @policy

  def policy(seats) do
    pins =
      for s <- seats,
          do: {s.slug, s.binding.binding_hash, s.config.config_hash} |> Tuple.to_list()

    Digest.term([@policy, pins])
  end

  # Do not let a fetch timestamp or rotating observation ID cause paid work.
  # Each read already enforces expiry, withdrawal, rights and source status.
  def fingerprint(inv, version) do
    semantic =
      for i <- inv.items do
        base =
          Map.take(
            i,
            ~w(source kind source_url attribution published_at meaning_ids permitted_use status pilot_role)
          )

        revision = if i["kind"] == "news", do: i["source_url"], else: i["revision"]
        [base, revision, Enum.map(i["spans"], & &1["sha256"])]
      end

    Digest.term([version, inv.target, inv.meanings, semantic])
  end

  def observe!(word, inv, version) do
    ^word = inv.target["word"]
    id = fingerprint(inv, version)

    {:ok, state} =
      Repo.transaction(fn ->
        Repo.query!(
          "UPDATE private_v25_jobs SET live=false WHERE word=$1 AND fingerprint<>$2 AND live",
          [word, id]
        )

        [[state]] =
          Repo.query!(
            """
            INSERT INTO private_v25_jobs(fingerprint,word,state) VALUES($1,$2,$3)
            ON CONFLICT(fingerprint) DO UPDATE SET live=true,checked_at=now()
            RETURNING state
            """,
            [id, word, if(inv.items == [], do: "withdrawn", else: "queued")]
          ).rows

        state
      end)

    {id, state}
  end

  def withdraw!(word),
    do: Repo.query!("UPDATE private_v25_jobs SET live=false WHERE word=$1 AND live", [word])

  def defer_until_reset! do
    Repo.query!("""
    UPDATE private_v25_jobs
    SET due_at=(date_trunc('day',now() AT TIME ZONE 'UTC') + interval '1 day') AT TIME ZONE 'UTC'
    WHERE state='queued' AND live
    """)
  end

  def claim!(id, panel) do
    Repo.query!(
      "UPDATE private_v25_jobs SET state='running',panel=$2 WHERE fingerprint=$1 AND live AND state='queued' AND due_at<=now()",
      [id, panel]
    ).num_rows == 1
  end

  def finish!(id, state, reason \\ nil) when state in ["done", "failed"] do
    1 =
      Repo.query!(
        "UPDATE private_v25_jobs SET state=$2,failure=$3 WHERE fingerprint=$1 AND state='running'",
        [id, state, reason]
      ).num_rows
  end

  # The session lock has been acquired, so a running row belongs to a lost
  # worker. A clean completion may be reconciled, never dispatched twice.
  def recover! do
    for [id, panel] <-
          Repo.query!("SELECT fingerprint,panel FROM private_v25_jobs WHERE state='running'").rows do
      events =
        Repo.query!("SELECT event FROM pilot_events WHERE panel=$1", [panel]).rows
        |> List.flatten()

      cond do
        "complete" in events and "stopped" not in events ->
          finish!(id, "done")

        events == [] and
            not File.exists?(
              "/Volumes/LLM Models/dictionary/private/pilot-" <> panel <> "-start.json"
            ) ->
          Repo.query!(
            "UPDATE private_v25_jobs SET state='queued',panel=NULL WHERE fingerprint=$1 AND state='running'",
            [id]
          )

        true ->
          finish!(id, "failed", "interrupted")
      end
    end
  end

  def scan!(words, version, reader) do
    for word <- words do
      try do
        inv = reader.(word)
        {id, state} = observe!(word, inv, version)

        %{
          word: word,
          id: id,
          state: state,
          coverage: Enum.frequencies_by(inv.items, & &1["kind"])
        }
      rescue
        _ ->
          withdraw!(word)
          %{word: word, state: "unavailable"}
      end
    end
  end

  def enough?(remaining), do: remaining >= 6 * Runtime.Endpoint.reservation_ms() + 30_000

  defp admit!(word, id, version, seats, context) do
    reader = fn -> inventory(word) end
    inv = reader.()
    ^id = fingerprint(inv, version)
    plan = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
    key = Runner.job_key(plan)
    true = not stopped?() and claim!(id, key)

    try do
      {:ok, result} = Window.matched!(reader, plan, context)
      ^id = fingerprint(reader.(), version)
      finish!(id, "done")
      %{word: word, state: "done", panel: result.selected, control: result.control.selected}
    rescue
      _ ->
        finish!(id, "failed", "dispatch_or_verification")
        raise "V25 stopped after claim. Review receipts before continuing."
    end
  end

  def inventory(word) do
    inv = Cohort.read!(word, :rich)
    put_in(inv, [:target, "edition_policy"], version())
  end

  # Project passages only while their current generation is still authorized.
  def compare!(word, seats) do
    inv = inventory(word)
    id = fingerprint(inv, policy(seats))

    [[panel, result, claim]] =
      Repo.query!(
        """
        SELECT j.panel,r.data,c.data FROM private_v25_jobs j
        JOIN pilot_events r ON r.panel=j.panel AND r.event='complete'
        JOIN pilot_events c ON c.panel=j.panel AND c.event='claimed'
        WHERE j.live AND j.state='done' AND j.word=$1 AND j.fingerprint=$2
        """,
        [word, id]
      ).rows

    true = claim["identity"] == Digest.term([inv, Enum.map(claim["bindings"], & &1["binding"])])
    items = Map.new(inv.items, &{&1["candidate_id"], &1})

    both =
      for ids <- [result["selected"], result["control"]["selected"]] do
        for key <- ids do
          i = Map.fetch!(items, key)

          %{
            source: i["source"],
            kind: i["kind"],
            attribution: i["attribution"],
            date: i["published_at"],
            text: Enum.map(i["spans"], & &1["text"])
          }
        end
      end

    order =
      if rem(:binary.first(:crypto.hash(:sha256, panel)), 2) == 0,
        do: both,
        else: Enum.reverse(both)

    %{word: word, editions: order, packet: claim["packet"]}
  end

  def cycle!(seats, context, mode) do
    :test = Mix.env()
    "p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
    install!()

    Repo.checkout(
      fn ->
        [[true]] = Repo.query!("select pg_try_advisory_lock($1)", [@lock]).rows

        try do
          recover!()
          version = policy(seats)
          jobs = scan!(Cohort.words(), version, &inventory/1)
          IO.puts(Jason.encode!(jobs))

          if mode == "--drain" do
            done =
              Repo.query!("SELECT DISTINCT word FROM private_v25_jobs WHERE state='done'").rows
              |> List.flatten()

            jobs = Enum.sort_by(jobs, &(&1.word in done))
            true = not Enum.any?(jobs, &(&1.state in ["failed", "unavailable"]))

            for j <- jobs, j.state == "queued", reduce: :ready do
              :stop ->
                :stop

              :ready ->
                %{"remaining_ms" => remaining, "day" => today} = Window.budget!()
                true = today == Date.to_iso8601(Date.utc_today())

                cond do
                  stopped?() ->
                    :stop

                  Time.compare(DateTime.to_time(DateTime.utc_now()), ~T[23:29:00]) != :lt ->
                    :stop

                  not enough?(remaining) ->
                    defer_until_reset!()

                    IO.puts("budget deferred")
                    :stop

                  Repo.query!(
                    "SELECT 1 FROM private_v25_jobs WHERE fingerprint=$1 AND due_at<=now()",
                    [j.id]
                  ).rows == [] ->
                    :ready

                  true ->
                    :ok = Runner.verify!(Runner.panel_key(j.word))
                    IO.puts(Jason.encode!(admit!(j.word, j.id, version, seats, context)))
                    :ready
                end
            end
          end
        after
          Repo.query!("select pg_advisory_unlock($1)", [@lock])
        end
      end,
      timeout: :infinity
    )
  end
end
