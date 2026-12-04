defmodule DevilsDictionary.Sources.EvidenceCoordinationTest do
  use DevilsDictionary.DataCase, async: false
  alias DevilsDictionary.{Repo, Registry, Sources}
  alias DevilsDictionary.Sources.{EvidenceLifecycle, EvidenceFetch}
  alias DevilsDictionary.Installation.DiscoveryProjection
  @moduletag :unboxed

  setup do
    ctx = DevilsDictionary.Fixtures.seed_catalog!()
    attrs = DevilsDictionary.Sources.UrbanDictionary.source_attrs()

    source =
      Repo.get_by(Sources.Source, slug: attrs.slug) ||
        Repo.insert!(Sources.Source.changeset(%Sources.Source{}, attrs))

    {:ok, lex} =
      Registry.create_lexeme(%{
        lemma: "coordination",
        slug: "coordination",
        language_tag: "en",
        part_of_speech: "noun"
      })

    %{ctx: ctx, source: source, lex: lex}
  end

  test "independent connections admit exactly one job for concurrent visits", c do
    parent = self()

    supervisor = start_supervised!(Task.Supervisor)

    tasks =
      for _ <- 1..8 do
        Task.Supervisor.async(supervisor, fn ->
          :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo, sandbox: false)
          send(parent, {:ready, self()})

          receive do
            :go -> EvidenceLifecycle.admit("crowd", "coordination", [c.lex.object_id])
          end
        end)
      end

    for _ <- tasks, do: assert_receive({:ready, _})
    Enum.each(tasks, &send(&1.pid, :go))
    outcomes = Enum.map(tasks, &Task.await(&1, 15_000))
    assert Enum.count(outcomes, &match?({:ok, {:admitted, _}}, &1)) == 1
    assert Enum.count(outcomes, &match?({:ok, {:coalesced, _}}, &1)) == 7
    assert Repo.aggregate(EvidenceFetch, :count) == 1

    assert Repo.aggregate(
             from(j in Oban.Job,
               where: j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker"
             ),
             :count
           ) == 1
  end

  test "spent shared budget defers without HTTP; a source cooldown cannot be bypassed", c do
    now = DateTime.utc_now()

    {:ok, {:admitted, f}} =
      EvidenceLifecycle.admit("crowd", "coordination", [c.lex.object_id], enqueue: false)

    f = Repo.update!(Ecto.Changeset.change(f, state: "running"))
    policy = DevilsDictionary.Discovery.Policy.for!("urban-dictionary")

    rows =
      for _ <- 1..policy.request_budget_limit,
          do: %{fetch_id: f.id, source_id: c.source.id, stage: "fixture:spent", attempted_at: now}

    Repo.insert_all("evidence_request_attempts", rows)
    assert {:error, :budget_exhausted} = EvidenceLifecycle.claim(f, "no_network", now)
    assert Repo.aggregate("evidence_request_attempts", :count) == policy.request_budget_limit
  end

  test "backup projection redacts all crowd passages, including historical revisions", c do
    secret = "DISPOSABLE-CROWD-TEXT-NEVER-IN-BUNDLE"

    raw = %{
      "evidence_term" => "coordination",
      "evidence" => secret,
      "attribution" => "Fixture contributor",
      "expires_at" => DateTime.to_iso8601(DateTime.add(DateTime.utc_now(), 3600))
    }

    {:ok, record} =
      Sources.upsert_record(c.source, %{external_id: "evidence:coordination:1", raw: raw})

    {:ok, _} =
      Sources.upsert_record(c.source, %{
        external_id: record.external_id,
        raw: Map.put(raw, "evidence", secret <> "-new")
      })

    conn =
      start_supervised!(
        {Postgrex,
         Keyword.take(Repo.config(), [:hostname, :port, :username, :password, :database])}
      )

    sql = DiscoveryProjection.plan(conn, DateTime.utc_now())["source_record_revisions"]

    rows =
      Repo.query!(
        "SELECT payload,revision_key FROM (" <> sql <> ") p WHERE source_record_id=$1",
        [record.id]
      ).rows

    assert length(rows) == 2

    for [payload, key] <- rows do
      assert payload["_evidence_redacted"]
      assert payload["attribution"] == "Fixture contributor"
      refute Jason.encode!(payload) =~ secret
      assert String.starts_with?(key, "redacted-evidence:")
    end
  end

  test "queue delay does not expire admission or grow generations", c do
    now = DateTime.utc_now()

    {:ok, {:admitted, f}} =
      EvidenceLifecycle.admit("crowd", "coordination", [c.lex.object_id], now: now)

    later = DateTime.add(now, 120)

    assert {:ok, {:coalesced, same}} =
             EvidenceLifecycle.admit("crowd", "coordination", [c.lex.object_id], now: later)

    assert same.generation == f.generation

    assert Repo.aggregate(
             from(j in Oban.Job,
               where: j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker"
             ),
             :count
           ) == 1

    Req.Test.stub(Sources.CrowdEvidence, fn conn -> Req.Test.json(conn, %{"list" => []}) end)

    assert {:error, :no_exact_definition} =
             EvidenceLifecycle.perform(f.id, f.generation,
               now: later,
               req_options: [plug: {Req.Test, Sources.CrowdEvidence}]
             )

    assert Repo.get!(EvidenceFetch, f.id).state == "empty"
  end

  test "on-visit and typed nominee writers share identity locks before source rows", c do
    qid = "Q900099"

    raw =
      put_in(
        DevilsDictionary.Discovery.Conformance.human(qid, "Concurrent film fixture"),
        ["claims", "P31"],
        [%{"mainsnak" => %{"datavalue" => %{"value" => %{"id" => "Q11424"}}}, "rank" => "normal"}]
      )

    source = c.ctx.sources["wikidata"]
    {:ok, _} = Sources.upsert_record(source, %{external_id: qid, raw: raw})

    {:ok, _} =
      Registry.create_sense(%{
        lexeme_id: c.lex.object_id,
        source_id: c.ctx.sources["wiktionary"].id,
        external_key: "concurrent-published-qid",
        gloss: "Synthetic published film identity.",
        metadata: %{"wikidata" => [qid]}
      })

    {:ok, attrs} = DevilsDictionary.Examples.TypedNominees.classify(qid, raw)
    parent = self()
    supervisor = start_supervised!(Task.Supervisor)

    writer =
      Task.Supervisor.async(supervisor, fn ->
        :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo, sandbox: false)

        Repo.transaction(fn ->
          Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1,0))", ["wikidata:" <> qid])

          send(parent, :writer_holds_qid)

          receive do
            :write -> :ok
          end

          {:ok, _} = Sources.upsert_record(source, %{external_id: qid, raw: raw})
          DevilsDictionary.Examples.TypedNominees.mint!(qid, attrs, "work")
        end)
      end)

    assert_receive :writer_holds_qid

    visit =
      Task.Supervisor.async(supervisor, fn ->
        :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo, sandbox: false)
        [[pid]] = Repo.query!("SELECT pg_backend_pid()", []).rows
        send(parent, {:visit_backend, pid})

        Repo.transaction(fn ->
          Sources.VisitIdentity.commit([c.lex.object_id], %{qids: [qid], entities: %{qid => raw}})
        end)
      end)

    assert_receive {:visit_backend, pid}
    assert_blocked(pid, System.monotonic_time(:millisecond) + 5000)
    send(writer.pid, :write)
    assert {:ok, {_id, true}} = Task.await(writer, 10_000)
    assert {:ok, %{"links_written" => 1}} = Task.await(visit, 10_000)

    assert Repo.aggregate(
             from(x in DevilsDictionary.Registry.ExternalIdentifier,
               where:
                 x.namespace == "wikidata" and x.external_id == ^qid and x.status == :verified
             ),
             :count
           ) == 1
  end

  test "actual queued jobs keep the cap binding after leases would have expired", c do
    for n <- 1..100 do
      %{fetch_id: n, generation: 1}
      |> Sources.EvidenceFetchWorker.new()
      |> Oban.insert!()
    end

    now = DateTime.add(DateTime.utc_now(), 3600)

    assert {:ok, {:deferred, :queue_full}} =
             EvidenceLifecycle.admit("crowd", "coordination", [c.lex.object_id], now: now)

    assert {:error, :queue_full} =
             Sources.CrowdEvidence.fetch("coordination", [c.lex.object_id], now: now)

    assert Repo.aggregate(EvidenceFetch, :count) == 0

    assert Repo.aggregate(
             from(j in Oban.Job,
               where: j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker"
             ),
             :count
           ) == 100
  end

  defp assert_blocked(pid, deadline) do
    [[blocked]] = Repo.query!("SELECT cardinality(pg_blocking_pids($1))>0", [pid]).rows

    unless blocked do
      assert System.monotonic_time(:millisecond) < deadline,
             "visit did not reach shared identity lock"

      assert_blocked(pid, deadline)
    end
  end
end
