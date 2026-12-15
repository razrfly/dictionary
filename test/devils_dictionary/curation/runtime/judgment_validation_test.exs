defmodule DevilsDictionary.Curation.Runtime.JudgmentValidationTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.JudgmentValidation, as: V

  defp sample do
    selected = %{
      "candidate_id" => "news",
      "meaning_id" => "sense:1",
      "evidence_ids" => ["span:1"],
      "reason_sha256" => String.duplicate("a", 64)
    }

    detail = %{
      "attempt_id" => 17,
      "state" => "completed",
      "outcome" => "accepted",
      "result" => %{"selected" => [selected]},
      "refusal_reasons" => []
    }

    result = %{"result" => %{"status" => "ok", "detail" => detail}}

    choice =
      Map.merge(Map.take(selected, ~w(candidate_id meaning_id evidence_ids)), %{
        "grounding" => "unmeasured",
        "reason_support" => "unmeasured",
        "principle_refs" => [],
        "critical_flags" => []
      })

    j = %{
      "version" => "persona-judgment-v2",
      "status" => "draft",
      "review_receipt" => nil,
      "blind_id" => "blind",
      "case_id" => "case",
      "evidence_hash" => "hash",
      "rated_at" => nil,
      "rater" => nil,
      "candidate_ids" => ["news"],
      "response" => %{"status" => "ok", "detail" => Map.delete(detail, "attempt_id")},
      "choice_judgments" => [choice],
      "ratings" =>
        Map.new(
          ~w(grounding usefulness persona_fidelity correct_abstention temporal_relevance),
          &{&1, "unmeasured"}
        ),
      "rubric" => %{},
      "notes" => nil
    }

    {j, result}
  end

  defp completed(j) do
    j
    |> Map.merge(%{
      "status" => "completed",
      "rater" => "human:test-reviewer",
      "rated_at" => "2026-12-04T16:00:00Z",
      "notes" => "Reviewed supplied explanation against source.",
      "review_receipt" => %{
        "attempt_id" => 17,
        "packet_hash" => "hash",
        "inspected_at" => "2026-12-04T15:59:00Z",
        "explanation_hashes" => [String.duplicate("a", 64)],
        "source_refs" => [%{"candidate_id" => "news"}]
      }
    })
    |> Map.put("ratings", %{
      "grounding" => "supported",
      "usefulness" => 2,
      "persona_fidelity" => 2,
      "correct_abstention" => "not_applicable",
      "temporal_relevance" => "appropriate"
    })
    |> update_in(["choice_judgments"], fn [c] ->
      [
        Map.merge(c, %{
          "grounding" => "supported",
          "reason_support" => "supported",
          "principle_refs" => ["principle:1"]
        })
      ]
    end)
  end

  test "draft and completed modes distinguish partial scoring" do
    {j, r} = sample()
    assert V.valid?(j, r, ["news", "unselected"], :draft)
    refute V.valid?(j, r, ["news"], :completed)
    assert V.valid?(completed(j), r, ["news"], :completed)
    refute V.valid?(Map.put(j, "status", "completed"), r, ["news"], :draft)
  end

  test "all required ratings are present and use declared types and vocabularies" do
    {j, r} = sample()

    for key <- ~w(grounding correct_abstention temporal_relevance usefulness persona_fidelity) do
      refute V.valid?(update_in(j, ["ratings"], &Map.delete(&1, key)), r, ["news"], :draft)

      for bad <- [nil, true, 99, "invented", %{}, []] do
        refute V.valid?(put_in(j, ["ratings", key], bad), r, ["news"], :draft)
      end

      refute V.valid?(
               put_in(completed(j), ["ratings", key], "unmeasured"),
               r,
               ["news"],
               :completed
             )
    end
  end

  test "exact response selections, meanings and span sets require one assessment each" do
    {j, r} = sample()
    [c] = j["choice_judgments"]

    for rows <- [
          [],
          [c, c],
          [Map.put(c, "candidate_id", "unselected")],
          [Map.put(c, "meaning_id", "wrong")],
          [Map.put(c, "evidence_ids", ["alien"])],
          [Map.put(c, "evidence_ids", ["span:1", "span:1"])]
        ] do
      refute V.valid?(Map.put(j, "choice_judgments", rows), r, ["news", "unselected"], :draft)
    end

    refute V.valid?(
             Map.put(j, "candidate_ids", ["unselected"]),
             r,
             ["news", "unselected"],
             :draft
           )

    refute V.valid?(
             put_in(j, ["response", "detail", "outcome"], "abstained"),
             r,
             ["news"],
             :draft
           )
  end

  test "completed choices cannot hide unmeasured grounding or reason support" do
    {j, r} = sample()

    for key <- ~w(grounding reason_support) do
      bad =
        update_in(completed(j), ["choice_judgments"], fn [c] ->
          [Map.put(c, key, "unmeasured")]
        end)

      refute V.valid?(bad, r, ["news"], :completed)
    end

    for key <- ~w(rater rated_at notes) do
      refute V.valid?(Map.put(completed(j), key, nil), r, ["news"], :completed)
    end
  end

  test "completed pages cannot conceal a wrong choice or a missing inspection receipt" do
    {j, r} = sample()

    bad =
      update_in(completed(j), ["choice_judgments"], fn [c] ->
        [Map.put(c, "grounding", "wrong")]
      end)

    refute V.valid?(bad, r, ["news"], :completed)
    refute V.valid?(Map.put(completed(j), "review_receipt", nil), r, ["news"], :completed)

    refute V.valid?(
             put_in(completed(j), ["review_receipt", "explanation_hashes"], ["unrelated"]),
             r,
             ["news"],
             :completed
           )
  end

  test "v2 generation grammar preserves the validator invariant instead of accepting contradictory output" do
    alias DevilsDictionary.Curation.{EvidenceSelection}
    alias DevilsDictionary.Curation.Runtime.EvidencePacket
    alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
    {:ok, frozen} = EvidencePacket.build(F.inventory(), now: F.now())

    assert %{"oneOf" => [select, abstain]} =
             EvidenceSelection.schema(frozen, "evidence-selection-v2")

    assert select["properties"]["decision"]["enum"] == ["select"]
    assert select["properties"]["selected"]["minItems"] == 1
    assert abstain["properties"]["decision"]["enum"] == ["abstain"]
    assert abstain["properties"]["selected"]["maxItems"] == 0

    assert EvidenceSelection.schema(frozen, "evidence-selection-v1") ==
             EvidenceSelection.schema(frozen)
  end

  test "v3 grammar binds candidate, meaning and span together and empty packets only abstain" do
    alias DevilsDictionary.Curation.EvidenceSelection
    alias DevilsDictionary.Curation.Runtime.EvidencePacket
    alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
    {:ok, frozen} = EvidencePacket.build(F.inventory(), now: F.now())
    %{"oneOf" => [selected, _]} = EvidenceSelection.schema(frozen, "evidence-selection-v3")
    choices = selected["properties"]["selected"]["items"]["oneOf"]

    for {schema, candidate} <- Enum.zip(choices, frozen.packet["candidates"]) do
      assert schema["properties"]["candidate_id"]["enum"] == [candidate["candidate_id"]]
      assert schema["properties"]["meaning_id"]["enum"] == candidate["meaning_ids"]

      assert schema["properties"]["evidence_ids"]["items"]["enum"] ==
               Enum.map(candidate["spans"], & &1["evidence_id"])
    end

    for version <- ~w(evidence-selection-v2 evidence-selection-v3) do
      empty = EvidenceSelection.schema(%{"candidates" => []}, version)
      assert empty["properties"]["decision"]["enum"] == ["abstain"]
      assert empty["properties"]["selected"]["maxItems"] == 0
    end
  end

  test "v4 declares its bounded output policy without shrinking the evidence inventory" do
    alias DevilsDictionary.Curation.{EvidenceSelection}
    alias DevilsDictionary.Curation.Runtime.EvidencePacket
    alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
    {:ok, frozen} = EvidencePacket.build(F.inventory(), now: F.now())
    %{"oneOf" => [selected, _]} = EvidenceSelection.schema(frozen, "evidence-selection-v4")
    assert selected["properties"]["selected"]["maxItems"] == 3

    choices =
      for c <- Enum.take(frozen.packet["candidates"], 4),
          do: %{
            "candidate_id" => c["candidate_id"],
            "meaning_id" => hd(c["meaning_ids"]),
            "evidence_ids" => Enum.map(c["spans"], & &1["evidence_id"]),
            "relation" => "literal",
            "reason" => "Synthetic source selection."
          }

    ballot = %{"decision" => "select", "selected" => choices}

    assert {:ok, _} =
             EvidenceSelection.validate_contract(
               ballot,
               frozen,
               F.inventory(),
               F.now(),
               "evidence-selection-v3"
             )

    assert {:error, :invalid_selection} =
             EvidenceSelection.validate_contract(
               ballot,
               frozen,
               F.inventory(),
               F.now(),
               "evidence-selection-v4"
             )

    assert length(selected["properties"]["selected"]["items"]["oneOf"]) ==
             length(frozen.packet["candidates"])

    assert selected["properties"]["selected"]["items"]["oneOf"]
           |> hd()
           |> get_in(["properties", "reason", "maxLength"]) == 200
  end

  test "v5 bounds evidence references to the available span count" do
    alias DevilsDictionary.Curation.EvidenceSelection
    alias DevilsDictionary.Curation.Runtime.EvidencePacket
    alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
    {:ok, frozen} = EvidencePacket.build(F.inventory(), now: F.now())
    %{"oneOf" => [selected, _]} = EvidenceSelection.schema(frozen, "evidence-selection-v5")
    choices = selected["properties"]["selected"]["items"]["oneOf"]

    for {schema, candidate} <- Enum.zip(choices, frozen.packet["candidates"]),
        do: assert(schema["properties"]["evidence_ids"]["maxItems"] == length(candidate["spans"]))

    assert selected["properties"]["selected"]["maxItems"] == 3
  end

  test "unrecognized execution statuses cannot become scored records" do
    {j, r} = sample()
    r = put_in(r, ["result", "status"], "fabricated")
    j = put_in(j, ["response", "status"], "fabricated")
    refute V.valid?(j, r, ["news"], :draft)
  end
end
