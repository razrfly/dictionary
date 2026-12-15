defmodule DevilsDictionary.Curation.Runtime.SelectionContractV16Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{Agents.PanelDossiers, EvidenceSelection, Runtime}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
  @old "evidence-selection-v15"
  @new "evidence-selection-v16"

  test "only the requested persona rendering changes, never the evidence or generic control" do
    {:ok, frozen} = Runtime.EvidencePacket.build(F.inventory(), now: F.now())

    for {_, manifest} <- PanelDossiers.all() do
      old = PanelDossiers.instruction(manifest)
      assert PanelDossiers.instruction(manifest, @old) == old
      new = PanelDossiers.instruction(manifest, @new)

      for principle <- manifest["dossier"]["principles"] ++ manifest["dossier"]["blind_spots"] do
        assert new =~ principle
      end

      assert new =~ "Abstain if none qualifies"
      assert new =~ "Never change or vote on the lead"
      refute new =~ manifest["dossier"]["positive_example"]
      [before, packet] = Runtime.evidence_messages(frozen, manifest, @old)
      [after_change, ^packet] = Runtime.evidence_messages(frozen, manifest, @new)
      assert String.replace(before.content, old, new) == after_change.content
    end

    {:ok, control} = PanelDossiers.fetch("generic-editor")

    assert Runtime.evidence_messages(frozen, control, @old) ==
             Runtime.evidence_messages(frozen, control, @new)
  end

  test "v16 keeps v15 schema, refusal, raw length and completion rules" do
    inv = F.inventory()
    {:ok, frozen} = Runtime.EvidencePacket.build(inv, now: F.now())
    assert EvidenceSelection.schema(frozen, @new) == EvidenceSelection.schema(frozen, @old)
    c = hd(frozen.packet["candidates"])

    row = %{
      "candidate_id" => c["candidate_id"],
      "meaning_id" => hd(c["meaning_ids"]),
      "evidence_ids" => [hd(c["spans"])["evidence_id"]],
      "relation" => "literal",
      "reason" => "A complete synthetic sentence."
    }

    for rows <- [
          [row, row],
          [%{row | "reason" => "Incomplete"}],
          [%{row | "reason" => String.duplicate("x", 200) <> "."}],
          [%{row | "evidence_ids" => ["unknown"]}]
        ] do
      obj = %{"decision" => "select", "selected" => rows}
      assert {:error, _} = EvidenceSelection.validate_contract(obj, frozen, inv, F.now(), @new)

      assert EvidenceSelection.diagnostics(obj, frozen, inv, F.now(), @new) ==
               EvidenceSelection.diagnostics(obj, frozen, inv, F.now(), @old)
    end

    assert ["output_limit"] ==
             EvidenceSelection.completion_diagnostics(
               %{"done" => true, "done_reason" => "length"},
               @new
             )
  end
end
