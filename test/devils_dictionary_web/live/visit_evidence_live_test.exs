defmodule DevilsDictionaryWeb.VisitEvidenceLiveTest do
  use DevilsDictionaryWeb.ConnCase, async: false
  import Ecto.Query
  alias DevilsDictionary.{Repo, Registry}
  alias DevilsDictionary.Sources.{EvidenceLifecycle, EvidenceFetch}
  alias DevilsDictionary.Discovery.Conformance

  test "a genuine non-pilot mount coalesces provisioning and refreshes after identifier completion",
       %{conn: conn} do
    ctx = DevilsDictionary.Fixtures.seed_catalog!()
    attrs = DevilsDictionary.Sources.UrbanDictionary.source_attrs()

    Repo.get_by(DevilsDictionary.Sources.Source, slug: attrs.slug) ||
      Repo.insert!(
        DevilsDictionary.Sources.Source.changeset(%DevilsDictionary.Sources.Source{}, attrs)
      )

    {:ok, lex} =
      Registry.create_lexeme(%{
        lemma: "phase2-new-word",
        slug: "phase2-new-word",
        language_tag: "en",
        part_of_speech: "noun",
        enriched_at: DateTime.utc_now(),
        source_ids: [ctx.sources["wiktionary"].id]
      })

    {:ok, _} =
      Registry.create_sense(%{
        lexeme_id: lex.object_id,
        source_id: ctx.sources["wiktionary"].id,
        external_key: "published-fixture-id",
        gloss: "Synthetic identifier-bearing sense.",
        metadata: %{"wikidata" => ["Q334"]},
        url: "https://example.test/fixture"
      })

    {:ok, view, _} = live(conn, "/on/phase2-new-word/materials")
    render(view)
    {:ok, second, _} = live(conn, "/on/phase2-new-word/materials")
    render(second)

    assert Repo.aggregate(
             from(j in Oban.Job,
               where: j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker"
             ),
             :count
           ) == 2

    f = Repo.get_by!(EvidenceFetch, kind: "identity")

    Req.Test.stub(DevilsDictionary.Absorb.Clients, fn c ->
      Req.Test.json(c, %{
        "entities" => %{"Q334" => Conformance.human("Q334", "Synthetic identified entity")}
      })
    end)

    assert {:ok, done} = EvidenceLifecycle.perform(f.id, f.generation)
    assert done.summary["links_written"] == 1
    render(view)
    assert DevilsDictionary.Discovery.PageEvidence.any?([lex.object_id])
    assert has_element?(view, "#evidence-provider-gaps", "linked")
    assert has_element?(view, "#substantive-evidence")

    for _ <- 1..3 do
      send(view.pid, {:evidence_ready, [lex.object_id]})
      render(view)
      render(view)
    end

    topics =
      Elixir.Registry.keys(DevilsDictionary.PubSub, view.pid)
      |> Enum.filter(&String.starts_with?(&1, "evidence:"))

    assert length(topics) == 2
    assert length(Enum.uniq(topics)) == 2

    render(second)

    assert Repo.aggregate(
             from(j in Oban.Job,
               where: j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker"
             ),
             :count
           ) == 2
  end
end
