defmodule DevilsDictionary.Curation.Runtime.SelectionContractV15Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.EvidenceSelection, as: Selection
  alias DevilsDictionary.Curation.Runtime.EvidencePacket
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F

  defp fixture do
    inv = F.inventory()
    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    candidate = hd(frozen.packet["candidates"])

    choice = %{
      "candidate_id" => candidate["candidate_id"],
      "meaning_id" => hd(candidate["meaning_ids"]),
      "evidence_ids" => [hd(candidate["spans"])["evidence_id"]],
      "relation" => "literal",
      "reason" => "A complete synthetic sentence."
    }

    {inv, frozen, choice}
  end

  defp validate(rows, inv, frozen, version \\ "evidence-selection-v15"),
    do:
      Selection.validate_contract(
        %{"decision" => "select", "selected" => rows},
        frozen,
        inv,
        F.now(),
        version
      )

  test "observed unfinished reasons remain rejected, without replacing their prefixes" do
    {inv, frozen, choice} = fixture()
    # First generated reasons from the permitted public-domain/government cohort.
    reasons = [
      "The passage vividly depicts a brutal, chaotic battle with massive casualties—cannons flattening thousands, muskets and bayonets killing tens of thousands—illustrating the literal, violent aspect of “w",
      "The NASA Hubble Mission Team’s 1991 measurement provides a concrete, peer‑reviewed determination of the Large Magellanic Cloud’s distance (169,000 light‑years ±5%), directly illustrating the word ‘the",
      "The quotation shows a concrete instance of gratitude—“he was overwhelmed with gratitude for their help”—demonstrating the feeling of thankfulness and appreciation defined in WordNet, which is directly",
      "The passage states NASA’s commitment to select SpaceX for a commercial human lander, promising to safely carry the next two American astronauts to the lunar surface. This concrete future commitment is"
    ]

    for reason <- reasons, version <- ~w(evidence-selection-v14 evidence-selection-v15) do
      assert length(String.codepoints(reason)) == 200

      assert {:error, :invalid_selection} =
               validate([Map.put(choice, "reason", reason)], inv, frozen, version)
    end
  end

  test "identical and differing objects with the same candidate and meaning are not deduplicated" do
    {inv, frozen, choice} = fixture()

    for second <- [choice, Map.put(choice, "reason", "A different complete explanation.")] do
      assert {:error, :invalid_selection} = validate([choice, second], inv, frozen)

      assert Selection.diagnostics(
               %{"decision" => "select", "selected" => [choice, second]},
               frozen,
               inv,
               F.now(),
               "evidence-selection-v15"
             ) == ["duplicate_selection"]
    end
  end

  test "candidate-ID uniqueness closes the different-meaning loophole only in the new version" do
    inv = F.inventory()

    item =
      F.item("multi", "quotation", "fixture", "Synthetic material.", %{
        "meaning_ids" => ["sense:fixture", "sense:second"]
      })

    inv = %{
      inv
      | items: [item],
        meanings:
          inv.meanings ++ [%{"meaning_id" => "sense:second", "label" => "Second synthetic sense"}]
    }

    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    candidate = hd(frozen.packet["candidates"])

    a = %{
      "candidate_id" => "multi",
      "meaning_id" => "sense:fixture",
      "evidence_ids" => [hd(candidate["spans"])["evidence_id"]],
      "relation" => "literal",
      "reason" => "A complete synthetic explanation."
    }

    b = %{a | "meaning_id" => "sense:second", "reason" => "Another complete explanation."}
    assert {:ok, _} = validate([a, b], inv, frozen, "evidence-selection-v14")
    assert {:error, :invalid_selection} = validate([a, b], inv, frozen)

    assert Selection.diagnostics(
             %{"decision" => "select", "selected" => [a, b]},
             frozen,
             inv,
             F.now(),
             "evidence-selection-v15"
           ) == ["duplicate_candidate"]
  end

  test "raw codepoint bound agrees with JSON Schema instead of trimmed grapheme length" do
    {inv, frozen, choice} = fixture()
    valid = String.duplicate("x", 199) <> "."
    assert {:ok, _} = validate([Map.put(choice, "reason", valid)], inv, frozen)

    for invalid <- [" " <> valid, String.duplicate("x", 198) <> "e\u0301."] do
      assert {:ok, _} =
               validate(
                 [Map.put(choice, "reason", invalid)],
                 inv,
                 frozen,
                 "evidence-selection-v14"
               )

      assert length(String.codepoints(invalid)) == 201

      assert {:error, :invalid_selection} =
               validate([Map.put(choice, "reason", invalid)], inv, frozen)
    end
  end

  test "schema cap and explicit normal completion remain unchanged; prose is not semantically verified" do
    {inv, frozen, choice} = fixture()

    assert Selection.schema(frozen, "evidence-selection-v15") ==
             Selection.schema(frozen, "evidence-selection-v14")

    assert Selection.completion_diagnostics(
             %{"done" => true, "done_reason" => "length"},
             "evidence-selection-v15"
           ) == ["output_limit"]

    assert {:ok, _} = validate([%{choice | "reason" => "This is peer-reviewed."}], inv, frozen)
    # Structural acceptance of this synthetic claim is not source-support approval.
    assert {:ok, []} =
             Selection.validate_contract(
               %{"decision" => "abstain", "selected" => []},
               frozen,
               inv,
               F.now(),
               "evidence-selection-v15"
             )

    assert Selection.guide_messages(
             [%{content: "Policy"}, %{content: "Evidence"}],
             "evidence-selection-v14"
           ) !=
             Selection.guide_messages(
               [%{content: "Policy"}, %{content: "Evidence"}],
               "evidence-selection-v15"
             )
  end
end
