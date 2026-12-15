defmodule DevilsDictionary.Curation.Runtime.GuidanceOnlyTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{EvidenceSelection, Digest}

  alias DevilsDictionary.Curation.Runtime.{
    RepairEvidence,
    EvidencePacket,
    DevelopmentCapture,
    ModelConfig
  }

  alias DevilsDictionary.Curation.Agents.PanelDossiers

  test "new identity changes guidance only across all ten unchanged inventories" do
    for spec <- RepairEvidence.cases() do
      {:ok, inv} = RepairEvidence.inventory(spec["word"])
      {:ok, f} = EvidencePacket.build(inv, now: DateTime.utc_now())
      {:ok, d} = PanelDossiers.fetch(spec["persona"])
      a = DevilsDictionary.Curation.Runtime.evidence_messages(f, d, "evidence-selection-v10")
      b = DevilsDictionary.Curation.Runtime.evidence_messages(f, d, "evidence-selection-v12")

      assert EvidenceSelection.schema(f, "evidence-selection-v10") ==
               EvidenceSelection.schema(f, "evidence-selection-v12")

      assert b ==
               DevilsDictionary.Curation.Runtime.evidence_messages(f, d, "evidence-selection-v11")

      assert List.last(a) == List.last(b)
      refute hd(a) == hd(b)

      candidate = hd(f.packet["candidates"])

      incomplete = %{
        "decision" => "select",
        "selected" => [
          %{
            "candidate_id" => candidate["candidate_id"],
            "meaning_id" => hd(candidate["meaning_ids"]),
            "evidence_ids" => [hd(candidate["spans"])["evidence_id"]],
            "relation" => "literal",
            "reason" => "An unfinished reason"
          }
        ]
      }

      assert {:error, :invalid_selection} =
               EvidenceSelection.validate_contract(
                 incomplete,
                 f,
                 inv,
                 DateTime.utc_now(),
                 "evidence-selection-v12"
               )

      {:ok, c} =
        DevelopmentCapture.exchange(
          Map.put(f, :evaluation, %{dossier: d}),
          {:ok,
           %{
             "message" => %{"content" => "{unfinished", "thinking" => "hidden"},
             "done_reason" => "length"
           }},
          %ModelConfig{
            model_name: "synthetic",
            generation: %{},
            output_contract_version: "evidence-selection-v12"
          },
          16384,
          RepairEvidence.version()
        )

      assert c.captured.response["message"]["content"] == "{unfinished"
      refute inspect(c) =~ "hidden\""
      assert c.captured.hidden_thinking_bytes == 6
      assert Digest.term(inv) == Digest.term(elem(RepairEvidence.inventory(spec["word"]), 1))
    end
  end
end
