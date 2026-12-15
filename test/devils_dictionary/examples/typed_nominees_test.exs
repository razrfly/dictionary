defmodule DevilsDictionary.Examples.TypedNomineesTest do
  use DevilsDictionary.DataCase, async: true
  import DevilsDictionary.WordFixtures
  import DevilsDictionary.AccountsFixtures
  alias DevilsDictionary.{Fixtures, Registry}
  alias DevilsDictionary.Accounts.Scope
  alias DevilsDictionary.Examples.{Seeder, Manifest, TypedNominees}
  alias DevilsDictionary.Discovery.Conformance

  test "all retained event rows plan, mint/retype, and repeat without revising claims" do
    ctx = Fixtures.seed_catalog!()
    user = user_fixture() |> Ecto.Changeset.change(internal_contributor: true) |> Repo.update!()
    war = word!(ctx, "war", ["wordnet"])
    justice = word!(ctx, "justice", ["wordnet"])
    sense!(ctx, war, "wordnet", gloss: "the waging of armed conflict against an enemy")
    sense!(ctx, justice, "wordnet", gloss: "the quality of being just or fair")

    {:ok, held} =
      Registry.create_entity(%{
        entity_kind: :concept,
        preferred_label: "Emu War",
        metadata: %{"wikidata_instance_of" => ["Q645883"]}
      })

    raw =
      put_in(Conformance.human("Q14665", "Emu War"), ["claims", "P31"], [
        %{"mainsnak" => %{"datavalue" => %{"value" => %{"id" => "Q645883"}}}, "rank" => "normal"}
      ])

    {:ok, record} =
      DevilsDictionary.Sources.upsert_record(ctx.sources["wikidata"], %{
        external_id: "Q14665",
        raw: raw
      })

    {:ok, _} =
      Registry.add_external_id(held.object_id, "wikidata", "Q14665", %{
        source_record_revision_id: record.current_revision.id
      })

    Req.Test.stub(DevilsDictionary.Absorb.Clients, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      entities =
        for qid <- String.split(conn.params["ids"], "|"), into: %{} do
          class = if qid == "Q223085", do: "Q198", else: "Q934744"
          raw = Conformance.human(qid, qid)

          raw =
            put_in(raw, ["claims", "P31"], [
              %{
                "mainsnak" => %{"datavalue" => %{"value" => %{"id" => class}}},
                "rank" => "normal"
              }
            ])

          {qid, raw}
        end

      Req.Test.json(conn, %{"entities" => entities})
    end)

    scope = Scope.for_user(user)
    file = Manifest.load!("priv/exemplars/farce-v1.json")
    {:ok, dry} = Seeder.run(file, scope, dry_run: true)
    assert dry.created == 0
    assert Enum.all?(dry.results, &(&1.outcome == :would_seed))
    assert Repo.reload!(held).entity_kind == :concept
    {:ok, first} = Seeder.run(file, scope, claim: fn _ -> {:ok, 0} end)
    assert first.created == 3
    assert first.minted == 2
    assert Repo.reload!(held).entity_kind == :event

    assert [%{"from" => "concept", "to" => "event"}] =
             Repo.reload!(held).metadata["classification_history"]

    [history] = Repo.reload!(held).metadata["classification_history"]
    assert history["wikidata_qid"] == "Q14665"
    assert history["source_record_revision_id"] == record.current_revision.id
    revisions = Repo.aggregate(DevilsDictionary.Claims.AssertionRevision, :count)
    {:ok, second} = Seeder.run(file, scope, claim: fn _ -> flunk("repeat must not fetch") end)
    assert second.held == 3
    assert Repo.aggregate(DevilsDictionary.Claims.AssertionRevision, :count) == revisions
    assert length(Repo.reload!(held).metadata["classification_history"]) == 1
  end

  test "untyped, redirected and mismatched items never become manifest kinds" do
    assert {:permanent, _} = TypedNominees.classify("Q1", %{"id" => "Q2"})
    assert {:permanent, _} = TypedNominees.classify("Q1", %{"id" => "Q1", "claims" => %{}})

    for class <- ["Q11424", "Q202866", "Q506240", "Q3305213", "Q571"] do
      raw =
        put_in(Conformance.human("Q900003", "Typed work fixture"), ["claims", "P31"], [
          %{"mainsnak" => %{"datavalue" => %{"value" => %{"id" => class}}}, "rank" => "normal"}
        ])

      assert {:ok, %{kind: :work}} = TypedNominees.classify("Q900003", raw)
    end

    assert :event == DevilsDictionary.Absorb.Sources.Wikidata.kind_from_classes(["Q645883"])
    assert :artifact == DevilsDictionary.Absorb.Sources.Wikidata.kind_from_classes(["Q8205328"])
  end

  test "work and artifact mints have source provenance, mismatch and rollback leave no identities" do
    Fixtures.seed_catalog!()

    for {qid, class, wanted} <- [{"Q900001", "Q571", "work"}, {"Q900002", "Q8205328", "artifact"}] do
      raw =
        put_in(Conformance.human(qid, "Fixture nominee"), ["claims", "P31"], [
          %{"mainsnak" => %{"datavalue" => %{"value" => %{"id" => class}}}, "rank" => "normal"}
        ])

      assert {:ok, attrs} = TypedNominees.classify(qid, raw)

      assert {:error, :fixture_rollback} =
               Repo.transaction(fn ->
                 {id, true} = TypedNominees.mint!(qid, attrs, wanted)

                 assert Repo.get!(DevilsDictionary.Registry.Entity, id).metadata[
                          "source_record_revision_id"
                        ]

                 Repo.rollback(:fixture_rollback)
               end)

      assert Registry.by_external_id("wikidata", qid) == nil

      assert {:error, {:unresolved, :subject_kind_mismatch}} =
               Repo.transaction(fn ->
                 TypedNominees.mint!(qid, attrs, "event")
               end)

      assert Registry.by_external_id("wikidata", qid) == nil
    end

    {:ok, unverified} =
      Registry.create_entity(%{
        entity_kind: :concept,
        preferred_label: "Unverified",
        metadata: %{"wikidata_instance_of" => ["Q198"]}
      })

    assert :error = TypedNominees.retype_kind(unverified, "event")
  end
end
