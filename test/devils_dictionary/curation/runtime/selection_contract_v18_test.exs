defmodule DevilsDictionary.Curation.Runtime.SelectionContractV18Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{Evidence, EvidenceSelection, Runtime.EvidencePacket}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
  @version "evidence-selection-v18"

  defp example(texts, anchors, reason) do
    payload = Map.new(Enum.with_index(texts), fn {s, i} -> {to_string(i), s} end)
    attrs = F.item("e", "quotation", "fixture", "example")
    e = Evidence.project(attrs, payload, Enum.map(Enum.sort(Map.keys(payload)), &[&1]))
    inv = %{F.inventory() | items: [e]}
    {:ok, f} = EvidencePacket.build(inv, now: F.now())
    ids = Enum.map(Enum.take(e["spans"], length(anchors)), & &1["evidence_id"])
    facts = Enum.map(anchors, fn {role, anchor} -> %{"role" => role, "anchor" => anchor} end)

    row = %{
      "candidate_id" => "e",
      "meaning_id" => "sense:fixture",
      "relation" => "literal",
      "evidence_ids" => ids,
      "facts" => facts,
      "reason" => reason
    }

    {%{"decision" => "select", "selected" => [row]}, f, inv}
  end

  defp check({out, f, inv}, codes) do
    assert EvidenceSelection.diagnostics(out, f, inv, F.now(), @version) == codes
    result = EvidenceSelection.validate_contract(out, f, inv, F.now(), @version)

    if codes == [] do
      assert {:ok, rows} = result
      refute Enum.any?(rows, &Map.has_key?(&1, "facts"))
    else
      assert {:error, _} = result
    end
  end

  test "binds anchors to cited spans in order and to the final explanation" do
    parts = ["A tenant seeks shelter.", "An owner seeks payment."]
    facts = [{"claim", "shelter"}, {"reply", "payment"}]
    check(example(parts, facts, "The dispute pits shelter against payment."), [])

    check(example(parts, Enum.reverse(facts), "The dispute pits shelter against payment."), [
      "fact_anchor"
    ])

    check(example(parts, facts, "The dispute concerns payment."), ["fact_anchor"])
  end

  test "an accuracy percentage cannot replace the value and unit" do
    measurement = fn reason ->
      example(
        [
          "A team measured the route.",
          "The value of 37,500 metres is accurate to within five percent."
        ],
        [{"detail", "route"}, {"measurement", "value"}],
        reason
      )
    end

    check(measurement.("The route value is accurate to within 5%."), [
      "missing_measurement_or_precision"
    ])

    check(measurement.("The route value is 37,500 metres."), ["missing_measurement_or_precision"])

    check(measurement.("The route value is 37,500 metres within 6%."), [
      "missing_measurement_or_precision"
    ])

    check(measurement.("The route value is 37,500 metres ±5%."), [])
  end

  test "one speaker cannot stand in for two labelled speakers" do
    voices = ["IRIS. I want rest.", "LEO. I prefer music."]
    check(example(voices, [{"perspective", "rest"}], "Iris wants rest."), ["missing_speaker"])

    check(
      example(
        voices,
        [{"perspective", "rest"}, {"perspective", "music"}],
        "Iris wants rest while Leo prefers music."
      ),
      []
    )
  end

  test "a denial does not suffice for a documented dispute" do
    dispute = ["They accused the director.", "The director denied prior knowledge."]

    check(example(dispute, [{"detail", "director"}], "The director denied it."), [
      "missing_dispute_side"
    ])

    check(
      example(
        dispute,
        [{"claim", "accused"}, {"reply", "denied"}],
        "The director was accused and denied prior knowledge."
      ),
      []
    )
  end

  test "quotation safeguard and truncation checks run before anchor acceptance" do
    check(example(["A bird sang."], [{"detail", "bird"}], "The bird sang 'invented words'."), [
      "uncited_quotation"
    ])

    check(example(["A bird sang."], [{"detail", "bird"}], "The bird sang until"), [
      "reason_incomplete"
    ])

    assert ["output_limit"] ==
             EvidenceSelection.completion_diagnostics(
               %{"done" => true, "done_reason" => "length"},
               @version
             )
  end

  test "rejects malformed or missing anchors and keeps historical validation" do
    {o, f, i} = example(["A bird sang."], [{"detail", "bird"}], "The bird sang.")
    [row] = o["selected"]
    stripped = %{o | "selected" => [Map.delete(row, "facts")]}
    check({stripped, f, i}, ["fact_count"])

    assert {:ok, _} =
             EvidenceSelection.validate_contract(
               stripped,
               f,
               i,
               F.now(),
               "evidence-selection-v17"
             )

    check({%{o | "selected" => [%{row | "facts" => [nil]}]}, f, i}, ["fact_anchor"])
    check({%{"decision" => "abstain", "selected" => []}, f, i}, [])
  end

  test "facts precede the reason and preserve the original 200 character cap" do
    {_, f, _} = example(["Some detail."], [{"detail", "detail"}], "Some detail.")
    [select, _] = EvidenceSelection.schema(f, @version)["oneOf"]
    [item] = get_in(select, ["properties", "selected", "items", "oneOf"])
    assert Enum.take(item["required"], -2) == ["facts", "reason"]
    assert item["properties"]["reason"]["maxLength"] == 200
    assert item["properties"]["facts"]["maxItems"] == 1
  end
end
