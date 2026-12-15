defmodule DevilsDictionary.Curation.Runtime.TaskStagesTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.{TaskStages, RepairEvidence, EvidencePacket, Attempt}
  alias DevilsDictionary.Curation.Agents.PanelDossiers

  setup do
    {:ok, inv} = RepairEvidence.inventory("accusation")
    now = DateTime.utc_now()
    {:ok, frozen} = EvidencePacket.build(inv, now: now)
    c = hd(frozen.packet["candidates"])

    choice = %{
      "candidate_id" => c["candidate_id"],
      "meaning_id" => hd(c["meaning_ids"]),
      "evidence_ids" => [hd(c["spans"])["evidence_id"]],
      "relation" => "literal"
    }

    {:ok,
     %{
       inv: inv,
       frozen: frozen,
       now: now,
       choice: choice,
       nomination: %{"decision" => "select", "selected" => [choice]}
     }}
  end

  test "nomination accepts exact commitments and genuine abstention", c do
    assert {:ok, [c.choice]} ==
             TaskStages.validate_nomination(c.nomination, c.frozen, c.inv, c.now)

    assert {:ok, []} ==
             TaskStages.validate_nomination(
               %{"decision" => "abstain", "selected" => []},
               c.frozen,
               c.inv,
               c.now
             )
  end

  test "invalid nominations cannot become successful abstentions", c do
    for n <- [
          Map.put(c.nomination, "decision", "abstain"),
          %{"decision" => "select", "selected" => []},
          Map.put(c.nomination, "selected", [Map.put(c.choice, "reason", "Unrequested.")]),
          Map.put(c.nomination, "selected", [Map.put(c.choice, "candidate_id", "absent")]),
          Map.put(c.nomination, "selected", [Map.put(c.choice, "evidence_ids", ["absent"])]),
          Map.put(c.nomination, "selected", [Map.put(c.choice, "meaning_id", "absent")]),
          Map.put(c.nomination, "selected", [c.choice, c.choice])
        ] do
      assert {:error, _} = TaskStages.validate_nomination(n, c.frozen, c.inv, c.now)
    end
  end

  test "nomination enforces candidate-kind relation and nonempty unique spans", c do
    for change <- [
          %{"relation" => "reported_event"},
          %{"evidence_ids" => []},
          %{"evidence_ids" => [hd(c.choice["evidence_ids"]), hd(c.choice["evidence_ids"])]}
        ] do
      assert {:error, _} =
               TaskStages.validate_nomination(
                 Map.put(c.nomination, "selected", [Map.merge(c.choice, change)]),
                 c.frozen,
                 c.inv,
                 c.now
               )
    end
  end

  test "stage two can reject but cannot change a commitment or rescue an incomplete reason", c do
    stage = %{"kind" => "explain", "nomination" => c.nomination}

    output =
      Map.put(c.nomination, "selected", [
        Map.put(c.choice, "reason", "This supplies a lexical sense.")
      ])

    assert {:ok, [_]} = TaskStages.validate_stage(output, c.frozen, c.inv, c.now, stage)

    assert {:ok, []} =
             TaskStages.validate_stage(
               %{"decision" => "abstain", "selected" => []},
               c.frozen,
               c.inv,
               c.now,
               stage
             )

    for change <- [
          %{"relation" => "editorial_analogy"},
          %{"reason" => "This is unfinished"},
          %{"reason" => String.duplicate("x", 201) <> "."}
        ] do
      bad = Map.put(output, "selected", [Map.merge(hd(output["selected"]), change)])
      assert {:error, _} = TaskStages.validate_stage(bad, c.frozen, c.inv, c.now, stage)
    end
  end

  test "both stages require explicit normal stop before considering any fragment", c do
    frozen =
      Map.put(c.frozen, :evaluation, %{
        contract: "evidence-task-structure-v1",
        stage: %{"kind" => "nominate"},
        reader: fn -> c.inv end
      })

    response = %{
      "done" => true,
      "done_reason" => "stop",
      "message" => %{"content" => Jason.encode!(c.nomination)}
    }

    assert {:ok, %{outcome: :accepted}} = TaskStages.validate_response(response, frozen, [])

    for reason <- [nil, "length", "unknown"] do
      assert {:refused, _, _} =
               TaskStages.validate_response(Map.put(response, "done_reason", reason), frozen, [])
    end

    assert {:refused, _, _} =
             TaskStages.validate_response(
               put_in(response, ["message", "content"], "{"),
               frozen,
               []
             )
  end

  test "chain rejects a failed, unrelated, changed binding or wrong config parent", c do
    binding = %{binding_hash: "frozen"}
    opts = [inventory: fn -> c.inv end, comparison: %{case: "matched-case"}, binding: binding]
    config = %{id: 42}

    parent = %Attempt{
      state: :completed,
      outcome: :accepted,
      model_config_id: 42,
      packet_hash: c.frozen.hash,
      purpose: :comparison,
      arm: "B1",
      comparison_case: "matched-case",
      packet_summary: %{
        "seat_binding" => %{"binding_hash" => "frozen"},
        "task_stage" => %{"kind" => "nominate"}
      },
      result: %{"selected" => c.nomination["selected"]}
    }

    assert TaskStages.valid_parent?(parent, config, c.frozen, c.nomination, opts)

    for change <- [
          %{outcome: :refused},
          %{state: :uncertain},
          %{model_config_id: 43},
          %{packet_hash: "other"},
          %{comparison_case: "other"},
          %{arm: "A"},
          %{packet_summary: %{}}
        ] do
      refute TaskStages.valid_parent?(
               struct(parent, change),
               config,
               c.frozen,
               c.nomination,
               opts
             )
    end

    refute TaskStages.valid_parent?(nil, config, c.frozen, c.nomination, opts)
  end

  test "stage schemas and instructions separate tasks without dropping persona or evidence", c do
    {:ok, dossier} = PanelDossiers.fetch("hitchens")
    stage = %{"kind" => "nominate"}
    schema = TaskStages.schema(c.frozen, stage)
    refute Jason.encode!(schema) =~ "\"reason\""
    messages = TaskStages.messages(c.frozen, dossier, stage)
    assert hd(messages).content =~ "Nomination stage"
    assert hd(messages).content =~ hd(dossier["dossier"]["principles"])
    assert List.last(messages).content =~ c.choice["candidate_id"]

    assert TaskStages.schema(c.frozen, %{"kind" => "explain"}) ==
             DevilsDictionary.Curation.EvidenceSelection.schema(
               c.frozen,
               "evidence-selection-v13"
             )
  end
end
