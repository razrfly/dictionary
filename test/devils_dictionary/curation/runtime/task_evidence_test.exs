defmodule DevilsDictionary.Curation.Runtime.TaskEvidenceTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.{TaskEvidence, EvidencePacket}

  test "exact three-case dataset keeps fixed lead outside eligible highlights with coverage intact" do
    for spec <- TaskEvidence.cases() do
      {:ok, inv} = TaskEvidence.inventory(spec["word"])
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      assert :ok == EvidencePacket.verify(frozen, inv, DateTime.utc_now())
      assert length(frozen.packet["candidates"]) == 1
      refute Enum.any?(frozen.packet["candidates"], &(&1["kind"] == "definition"))
      assert frozen.packet["target"]["fixed_lead"]["role"] =~ "not eligible"
      candidate = hd(frozen.packet["candidates"])
      text = Enum.map_join(candidate["spans"], " ", & &1["text"])

      case spec["word"] do
        "flattery" ->
          assert candidate["source_genre"] == "fictional_fable"
          assert text =~ "cheese"
          assert length(candidate["spans"]) == 2

        "distance" ->
          assert text =~ "within five percent"
          assert candidate["attribution"] =~ "1991-01-16"

        "gratitude" ->
          assert candidate["source_genre"] == "dictionary_usage_example"
          assert text =~ "gratitude"
      end
    end
  end
end
