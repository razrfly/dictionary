for file <- ~w(offline fresh panel queue page),
    do: Code.require_file("../../scripts/phase5a/#{file}.ex", __DIR__)

defmodule DevilsDictionary.PrivatePanel.RecordTest do
  use DevilsDictionary.DataCase, async: true
  alias DevilsDictionary.{Registry, Repo, Lexicon, PrivatePanel}
  alias DevilsDictionary.Curation.{Candidates, Evidence}
  alias DevilsDictionary.Sources.{Catalog, CrowdEvidence, EvidenceLifecycle}

  test "a withdrawn contribution disappears from the inventory and the deadline redacts its private revision" do
    ctx = Catalog.seed!()

    {:ok, lex} =
      Registry.create_lexeme(%{
        lemma: "nepotism",
        slug: "nepotism",
        language_tag: "en",
        part_of_speech: "noun",
        source_ids: [ctx.sources["wordnet"].id],
        enriched_at: DateTime.utc_now()
      })

    Req.Test.stub(CrowdEvidence, fn conn ->
      Req.Test.json(conn, %{
        "list" => [
          %{
            "word" => "nepotism",
            "defid" => 124,
            "definition" => "Temporary test passage",
            "author" => "Test contributor",
            "written_on" => "2021-01-01T00:00:00Z",
            "permalink" => "https://www.urbandictionary.com/define.php?term=nepotism&defid=124"
          }
        ]
      })
    end)

    now = DateTime.utc_now()

    {:ok, record} =
      CrowdEvidence.fetch("nepotism", [lex.object_id],
        now: now,
        req_options: [plug: {Req.Test, CrowdEvidence}]
      )

    lead =
      Evidence.project(
        %{
          "candidate_id" => "lead",
          "revision" => %{"id" => 1},
          "source" => "bierce",
          "kind" => "definition",
          "status" => "ok",
          "source_url" => "https://example.org/lead",
          "attribution" => "Test source",
          "meaning_ids" => ["lexeme:99"],
          "observed_at" => DateTime.to_iso8601(now),
          "permitted_use" => %{"display" => true, "model_input" => true}
        },
        %{"body" => "Test lead"},
        [["body"]]
      )

    base = PrivatePanel.Offline.freeze([lead], "lead", ["lexeme:99"], now)

    snapshot = fn at ->
      page = Lexicon.lookup("nepotism") |> Lexicon.WordPage.build(viewer: :public)

      PrivatePanel.Fresh.merge(
        base,
        Candidates.evidence_for_page(page, now: at),
        ["urban-dictionary"],
        at
      )
    end

    assert [%{text: "Temporary test passage", meaning: "lexeme:99"}] = snapshot.(now).sources
    deadline = DateTime.add(now, 86_400)
    assert [] == snapshot.(deadline).sources
    Repo.update!(Ecto.Changeset.change(record, display_allowed: false))
    assert [] == snapshot.(now).sources
    assert EvidenceLifecycle.cleanup(now: deadline) >= 1

    [[payload]] =
      Repo.query!("SELECT payload FROM source_record_revisions WHERE source_record_id=$1", [
        record.id
      ]).rows

    assert payload["_evidence_redacted"]
    refute Map.has_key?(payload, "evidence")
  end
end
