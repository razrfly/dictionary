defmodule DevilsDictionary.Curation.Runtime.CompletionMetadataTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.EvidenceSelection
  alias DevilsDictionary.Curation.Runtime.{RepairEvidence, EvidencePacket}
  alias DevilsDictionary.Curation.Agents.PanelDossiers

  test "v14 requires explicit normal completion; historical metadata rules stay unchanged" do
    assert EvidenceSelection.completion_diagnostics(
             %{"done" => true, "done_reason" => "stop"},
             "evidence-selection-v14"
           ) == []

    for reason <- [nil, "unknown", "timeout", ""] do
      response = %{"done" => true, "done_reason" => reason}

      assert EvidenceSelection.completion_diagnostics(response, "evidence-selection-v14") == [
               "unknown_generation_stop"
             ]

      assert EvidenceSelection.completion_diagnostics(response, "evidence-selection-v13") == []
    end

    assert EvidenceSelection.completion_diagnostics(
             %{"done" => false, "done_reason" => "stop"},
             "evidence-selection-v14"
           ) == ["generation_not_done"]

    assert EvidenceSelection.completion_diagnostics(
             %{"done" => true, "done_reason" => "length"},
             "evidence-selection-v14"
           ) == ["output_limit"]
  end

  test "new completion identity changes no schema or persona instruction" do
    for spec <- RepairEvidence.cases() do
      {:ok, inv} = RepairEvidence.inventory(spec["word"])
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      {:ok, dossier} = PanelDossiers.fetch(spec["persona"])

      assert EvidenceSelection.schema(frozen, "evidence-selection-v14") ==
               EvidenceSelection.schema(frozen, "evidence-selection-v13")

      assert DevilsDictionary.Curation.Runtime.evidence_messages(
               frozen,
               dossier,
               "evidence-selection-v14"
             ) ==
               DevilsDictionary.Curation.Runtime.evidence_messages(
                 frozen,
                 dossier,
                 "evidence-selection-v13"
               )
    end
  end
end
