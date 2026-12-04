defmodule DevilsDictionary.Sources.EvidenceLifecycleTest do
  use DevilsDictionary.DataCase, async: true
  import DevilsDictionary.CurationFixtures
  alias DevilsDictionary.{Sources, Repo}
  alias DevilsDictionary.Sources.{Source, CrowdEvidence, EvidenceLifecycle, EvidenceFetch}
  alias DevilsDictionary.Corpus.SourceRecordRevision

  setup do
    ctx = world!()
    attrs = DevilsDictionary.Sources.UrbanDictionary.source_attrs()

    source =
      Repo.get_by(Source, slug: attrs.slug) || Repo.insert!(Source.changeset(%Source{}, attrs))

    Map.put(ctx, :crowd_source, source)
  end

  defp response do
    %{
      "list" => [
        %{
          "word" => "love",
          "defid" => 98761,
          "definition" => "Disposable fixture passage.",
          "author" => "Fixture contributor",
          "written_on" => "2020-01-01T00:00:00Z",
          "permalink" => "https://www.urbandictionary.com/define.php?term=love&defid=98761"
        }
      ]
    }
  end

  test "same canonical page coalesces, caches and redacts physically at expiry", ctx do
    now = ~U[2026-12-04 10:00:00.000000Z]
    ids = [ctx.love.object_id]

    assert {:ok, {:admitted, f}} =
             EvidenceLifecycle.admit("crowd", "love", ids, now: now, enqueue: false)

    assert {:ok, {:coalesced, same}} =
             EvidenceLifecycle.admit("crowd", "LOVE", ids ++ ids, now: now, enqueue: false)

    assert same.id == f.id
    Req.Test.stub(CrowdEvidence, fn conn -> Req.Test.json(conn, response()) end)
    opts = [now: now, req_options: [plug: {Req.Test, CrowdEvidence}]]
    assert {:ok, done} = EvidenceLifecycle.perform(f.id, f.generation, opts)
    assert {:ok, record} = CrowdEvidence.fetch("love", ids, opts)
    assert record.id == done.source_record_id
    assert Repo.aggregate("evidence_request_attempts", :count) == 1
    assert EvidenceLifecycle.cleanup(now: DateTime.add(now, 86_399)) == 0
    assert EvidenceLifecycle.cleanup(now: DateTime.add(now, 86_400)) == 1
    assert EvidenceLifecycle.cleanup(now: DateTime.add(now, 86_400)) == 0

    rev =
      Repo.one!(
        from r in SourceRecordRevision,
          where: r.source_record_id == ^record.id,
          select: %{r | payload: r.payload}
      )

    assert rev.payload["_evidence_redacted"]
    refute Jason.encode!(rev.payload) =~ "Disposable fixture passage"
    assert Sources.raw(record) == nil

    assert {:ok, {:admitted, fresh}} =
             EvidenceLifecycle.admit("crowd", "love", ids,
               now: DateTime.add(now, 86_400),
               enqueue: false
             )

    assert fresh.generation == f.generation + 1
    assert {:error, :stale_fetch} = EvidenceLifecycle.perform(f.id, f.generation, opts)
  end

  test "failed source cooldown spends no extra requests and can be retried", ctx do
    now = DateTime.utc_now()
    Req.Test.stub(CrowdEvidence, fn conn -> Req.Test.json(conn, %{"list" => []}) end)
    opts = [now: now, req_options: [plug: {Req.Test, CrowdEvidence}]]

    assert {:error, :no_exact_definition} =
             CrowdEvidence.fetch("love", [ctx.love.object_id], opts)

    assert {:error, :no_exact_definition} =
             CrowdEvidence.fetch("love", [ctx.love.object_id], opts)

    assert Repo.aggregate("evidence_request_attempts", :count) == 1
    assert Repo.one!(EvidenceFetch).state == "empty"
  end

  test "disable between request and commit fences out the payload", ctx do
    Req.Test.stub(CrowdEvidence, fn conn ->
      Repo.update!(Ecto.Changeset.change(ctx.crowd_source, active: false))
      Req.Test.json(conn, response())
    end)

    assert {:error, :stale_fetch} =
             CrowdEvidence.fetch("love", [ctx.love.object_id],
               req_options: [plug: {Req.Test, CrowdEvidence}]
             )

    refute Repo.exists?(
             from r in Sources.SourceRecord, where: r.source_id == ^ctx.crowd_source.id
           )
  end

  test "429 defers the provider and repeated visits do not spend another request", ctx do
    Req.Test.stub(CrowdEvidence, fn conn ->
      conn
      |> Plug.Conn.put_resp_header("retry-after", "3600")
      |> Plug.Conn.send_resp(429, "limited")
    end)

    opts = [req_options: [plug: {Req.Test, CrowdEvidence}]]
    assert {:error, :budget_exhausted} = CrowdEvidence.fetch("love", [ctx.love.object_id], opts)
    assert {:error, :budget_exhausted} = CrowdEvidence.fetch("love", [ctx.love.object_id], opts)
    assert Repo.aggregate("evidence_request_attempts", :count) == 1
    assert Repo.one!(EvidenceFetch).state == "deferred"

    assert DateTime.diff(Repo.reload!(ctx.crowd_source).discovery_retry_after, DateTime.utc_now()) >=
             3590
  end

  test "malformed and historical expired payloads are redacted with audit attribution", ctx do
    raw = %{
      "evidence_term" => "love",
      "evidence" => "Disposable historical secret",
      "expires_at" => "not-a-date",
      "attribution" => "Fixture contributor"
    }

    {:ok, rec} =
      Sources.upsert_record(ctx.crowd_source, %{external_id: "expired-history", raw: raw})

    {:ok, _} =
      Sources.upsert_record(ctx.crowd_source, %{
        external_id: rec.external_id,
        raw: Map.put(raw, "evidence", "Newer disposable secret")
      })

    assert EvidenceLifecycle.cleanup() == 2

    rows =
      Repo.all(
        from r in SourceRecordRevision, where: r.source_record_id == ^rec.id, select: r.payload
      )

    assert Enum.all?(
             rows,
             &(&1["_evidence_redacted"] and &1["attribution"] == "Fixture contributor")
           )

    refute Jason.encode!(rows) =~ "secret"
  end

  test "positive cooldown never extends the source passage's actual expiry", ctx do
    now = DateTime.utc_now()
    Req.Test.stub(CrowdEvidence, fn conn -> Req.Test.json(conn, response()) end)

    {:ok, record} =
      CrowdEvidence.fetch("love", [ctx.love.object_id],
        now: now,
        req_options: [plug: {Req.Test, CrowdEvidence}]
      )

    raw = Sources.raw(record) |> Map.put("expires_at", DateTime.to_iso8601(DateTime.add(now, 5)))

    {:ok, _} =
      Sources.upsert_record(ctx.crowd_source, %{external_id: record.external_id, raw: raw})

    old = Repo.one!(EvidenceFetch)
    assert DateTime.compare(old.retry_after, DateTime.add(now, 6)) == :gt

    assert {:ok, {:admitted, fresh}} =
             EvidenceLifecycle.admit("crowd", "love", [ctx.love.object_id],
               now: DateTime.add(now, 6),
               enqueue: false
             )

    assert fresh.generation == old.generation + 1
  end
end
