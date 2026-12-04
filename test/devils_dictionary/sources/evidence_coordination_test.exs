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

    tasks =
      for _ <- 1..8 do
        Task.async(fn ->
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
end
