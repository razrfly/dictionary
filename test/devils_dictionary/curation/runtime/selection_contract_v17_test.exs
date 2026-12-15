defmodule DevilsDictionary.Curation.Runtime.SelectionContractV17Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{EvidenceSelection, Runtime, Agents.PanelDossiers}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
  @old "evidence-selection-v16"
  @new "evidence-selection-v17"
  defp sample(reason) do
    inv = F.inventory()
    {:ok, frozen} = Runtime.EvidencePacket.build(inv, now: F.now())
    c = Enum.find(frozen.packet["candidates"], &(&1["candidate_id"] == "quote"))

    row = %{
      "candidate_id" => c["candidate_id"],
      "meaning_id" => hd(c["meaning_ids"]),
      "evidence_ids" => [hd(c["spans"])["evidence_id"]],
      "relation" => "literal",
      "reason" => reason
    }

    {%{"decision" => "select", "selected" => [row]}, frozen, inv}
  end

  test "a label, another candidate or invented words cannot authorize a quotation" do
    for phrase <- [
          "'Fixture meaning of nepotism'",
          "“favoritism to relatives”",
          "«invented words»",
          ~s("invented words"),
          "‘invented words’",
          "'public office' and 'missing phrase'"
        ] do
      {o, f, i} = sample("The speaker says " <> phrase <> ".")
      assert {:ok, _} = EvidenceSelection.validate_contract(o, f, i, F.now(), @old)

      assert {:error, :invalid_selection} =
               EvidenceSelection.validate_contract(o, f, i, F.now(), @new)

      assert ["uncited_quotation"] == EvidenceSelection.diagnostics(o, f, i, F.now(), @new)
    end
  end

  test "exact words in the selected span, contractions and abstention remain valid" do
    for text <- [
          "The speaker's point is that 'public office should not be inherited'.",
          "They don’t say it’s inherited.",
          "The speaker says “public office should not be inherited.”"
        ] do
      {o, f, i} = sample(text)
      assert {:ok, _} = EvidenceSelection.validate_contract(o, f, i, F.now(), @new)

      assert {:ok, []} =
               EvidenceSelection.validate_contract(
                 %{"decision" => "abstain", "selected" => []},
                 f,
                 i,
                 F.now(),
                 @new
               )

      assert [] == EvidenceSelection.diagnostics(o, f, i, F.now(), @new)
    end
  end

  test "output bounds, incomplete qualification refusals and original packets stay intact" do
    {o, f, i} = sample("The measurement is accurate to within five")
    assert ["reason_incomplete"] == EvidenceSelection.diagnostics(o, f, i, F.now(), @new)
    assert {:error, _} = EvidenceSelection.validate_contract(o, f, i, F.now(), @new)

    assert ["output_limit"] ==
             EvidenceSelection.completion_diagnostics(
               %{"done" => true, "done_reason" => "length"},
               @new
             )

    assert EvidenceSelection.schema(f, @old) == EvidenceSelection.schema(f, @new)

    for {_, m} <- PanelDossiers.all() do
      [prior, p] = Runtime.evidence_messages(f, m, @old)
      [current, ^p] = Runtime.evidence_messages(f, m, @new)
      assert String.starts_with?(current.content, prior.content)
      assert current.content =~ "Evidence comes only from the cited spans"
    end
  end
end
