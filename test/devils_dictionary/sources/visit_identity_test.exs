defmodule DevilsDictionary.Sources.VisitIdentityTest do
  use DevilsDictionary.DataCase, async: true
  alias DevilsDictionary.{Fixtures, Registry, Repo}
  alias DevilsDictionary.Sources.{VisitIdentity, EvidenceLifecycle, EvidenceFetch}
  alias DevilsDictionary.Discovery.Conformance

  test "a new non-pilot word fetches only published QIDs and links only the matching sense" do
    ctx = Fixtures.seed_catalog!()

    {:ok, lexeme} =
      Registry.create_lexeme(%{
        lemma: "phase2-quark",
        slug: "phase2-quark",
        language_tag: "en",
        part_of_speech: "noun"
      })

    {:ok, matching} =
      Registry.create_sense(%{
        lexeme_id: lexeme.object_id,
        source_id: ctx.sources["wiktionary"].id,
        external_key: "matching",
        gloss: "A source-attested meaning.",
        metadata: %{"wikidata" => ["Q334"]}
      })

    {:ok, wrong} =
      Registry.create_sense(%{
        lexeme_id: lexeme.object_id,
        source_id: ctx.sources["wiktionary"].id,
        external_key: "wrong",
        gloss: "A distinct sense without an identifier."
      })

    assert VisitIdentity.missing([lexeme.object_id]) == ["Q334"]

    Req.Test.stub(DevilsDictionary.Absorb.Clients, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.params["ids"] == "Q334"
      Req.Test.json(conn, %{"entities" => %{"Q334" => Conformance.human("Q334", "Fixture name")}})
    end)

    ids = [lexeme.object_id]

    assert {:ok, {:admitted, f}} =
             EvidenceLifecycle.admit("identity", lexeme.lemma, ids, enqueue: false)

    assert {:ok, done} = EvidenceLifecycle.perform(f.id, f.generation)
    assert done.summary["qids_fetched"] == 1
    assert done.summary["links_written"] == 1
    assert VisitIdentity.missing(ids) == []

    [[linked]] =
      Repo.query!(
        "SELECT count(*) FROM assertion_revisions r JOIN predicates p ON p.id=r.predicate_id WHERE r.subject_object_id=$1 AND r.is_current AND p.key='refers_to'",
        [matching.object_id]
      ).rows

    [[unlinked]] =
      Repo.query!(
        "SELECT count(*) FROM assertion_revisions r JOIN predicates p ON p.id=r.predicate_id WHERE r.subject_object_id=$1 AND r.is_current AND p.key='refers_to'",
        [wrong.object_id]
      ).rows

    assert linked == 1
    assert unlinked == 0

    assert {:ok, {:cached, same}} =
             EvidenceLifecycle.admit("identity", lexeme.lemma, ids, enqueue: false)

    assert same.id == f.id
    assert Repo.aggregate("lexeme_link_attempts", :count) == 1
    assert Repo.one!(EvidenceFetch).outcome == "linked"
  end

  test "more than five published identifiers remain bounded and a spent budget records deferral" do
    ctx = Fixtures.seed_catalog!()

    {:ok, l} =
      Registry.create_lexeme(%{
        lemma: "bounded-qids",
        slug: "bounded-qids",
        language_tag: "en",
        part_of_speech: "noun"
      })

    qids = Enum.map(1..9, &"Q900#{&1}")

    {:ok, _} =
      Registry.create_sense(%{
        lexeme_id: l.object_id,
        source_id: ctx.sources["wiktionary"].id,
        external_key: "bounded",
        gloss: "Synthetic sense with published identifier fixtures.",
        metadata: %{"wikidata" => qids}
      })

    assert length(VisitIdentity.missing([l.object_id])) == 5

    {:ok, {:admitted, f}} =
      EvidenceLifecycle.admit("identity", l.lemma, [l.object_id], enqueue: false)

    policy = DevilsDictionary.Discovery.Policy.for!("wikidata")
    now = DateTime.utc_now()

    Repo.insert_all(
      "evidence_request_attempts",
      for(
        _ <- 1..policy.request_budget_limit,
        do: %{fetch_id: f.id, source_id: f.source_id, stage: "fixture:spent", attempted_at: now}
      )
    )

    assert {:error, :budget_exhausted} = EvidenceLifecycle.perform(f.id, f.generation)

    [[outcome]] =
      Repo.query!("SELECT outcome FROM lexeme_link_attempts WHERE lexeme_id=$1", [l.object_id]).rows

    assert outcome == "deferred_budget"
    assert Registry.by_external_id("wikidata", hd(qids)) == nil
  end
end
