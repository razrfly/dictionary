defmodule DevilsDictionary.Curation.Runtime.SelectionContractV19Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{Evidence, EvidenceSelection, Runtime.EvidencePacket}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F
  @version "evidence-selection-v19"

  defp example(texts, anchors, reason) do
    payload = Map.new(Enum.with_index(texts), fn {s, i} -> {to_string(i), s} end)
    attrs = F.item("e", "quotation", "fixture", "example")
    e = Evidence.project(attrs, payload, Enum.map(Enum.sort(Map.keys(payload)), &[&1]))
    inv = %{F.inventory() | items: [e]}
    {:ok, f} = EvidencePacket.build(inv, now: F.now())
    ids = Enum.map(Enum.take(e["spans"], length(anchors)), & &1["evidence_id"])

    row = %{
      "candidate_id" => "e",
      "meaning_id" => "sense:fixture",
      "relation" => "literal",
      "evidence_ids" => ids,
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

  test "source lookup uses exact references and both speakers" do
    parts = ["IRIS. I want rest.", "LEO. I prefer music."]
    {out, f, inv} = example(parts, [1, 2], "Iris wants rest while Leo prefers music.")
    check({out, f, inv}, [])
    [citation] = DevilsDictionary.Curation.FactCoverage.citations(out["selected"], f)
    assert Enum.map(citation["spans"], & &1["text"]) == parts
    assert citation["attribution"] == hd(f.packet["candidates"])["attribution"]
    check(example(parts, [1], "Iris wants rest."), ["missing_speaker"])
    check(example(parts, [1, 2], "Iris wants rest."), ["missing_speaker"])
  end

  test "report needs original year and attribution as well as value and precision" do
    parts = ["The value of 37,500 metres is accurate to within five percent."]
    {out, f, _} = example(parts, [1], "The value is 37,500 metres within 5%.")
    f = put_in(f, [:packet, "candidates", Access.at(0), "published_at"], "1998-02-01T00:00:00Z")

    assert DevilsDictionary.Curation.FactCoverage.citation_checks(out["selected"], f) == [
             "missing_report_year",
             "missing_report_attribution"
           ]

    rows = [
      Map.put(hd(out["selected"]), "reason", "In 1998 the team reported 37,500 metres within 5%.")
    ]

    assert DevilsDictionary.Curation.FactCoverage.citation_checks(rows, f) == []
  end

  test "unquoted source cannot license fabricated quotation" do
    check(example(["A bird sang."], [1], "The author says “a lion roared”."), [
      "uncited_quotation"
    ])
  end

  test "model cannot inject attribution or orphan references" do
    {out, f, inv} = example(["A bird sang."], [1], "A bird sang.")

    for {key, v} <- [{"attribution", "Forged"}, {"facts", []}, {"evidence_ids", ["unknown"]}] do
      bad = put_in(out, ["selected", Access.at(0), key], v)
      assert {:error, _} = EvidenceSelection.validate_contract(bad, f, inv, F.now(), @version)
    end
  end
end
