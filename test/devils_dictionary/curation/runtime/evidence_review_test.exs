defmodule DevilsDictionary.Curation.Runtime.EvidenceReviewTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.{EvidencePacket, EvidenceReview}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F

  test "explanation and exact sources are inspectable only inside a fresh bounded window" do
    clock = start_supervised!({Agent, fn -> F.now() end})

    review =
      start_supervised!({EvidenceReview, ttl_ms: 1000, now: fn -> Agent.get(clock, & &1) end})

    inv = F.inventory()
    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    c = hd(frozen.packet["candidates"])
    selected = [%{"candidate_id" => c["candidate_id"], "reason" => "Synthetic explanation."}]

    send(
      review,
      {:evidence_review, 17, %{frozen: frozen, reader: fn -> inv end, selected: selected}}
    )

    assert {:ok, shown} = EvidenceReview.inspect_attempt(review, 17)
    assert shown.selected == selected
    refute inspect(:sys.get_status(review)) =~ "Synthetic explanation."
    assert hd(shown.sources)["spans"] == c["spans"]
    refute Map.has_key?(shown.receipt, :reason)
    Agent.update(clock, fn t -> DateTime.add(t, 2, :second) end)
    assert {:error, :review_expired_or_stale} = EvidenceReview.inspect_attempt(review, 17)
    assert {:error, :review_unavailable} = EvidenceReview.inspect_attempt(review, 17)
  end

  test "withdrawn or changed source is withheld immediately" do
    inv = F.inventory()
    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    review = start_supervised!({EvidenceReview, now: &F.now/0})

    send(
      review,
      {:evidence_review, 18,
       %{frozen: frozen, reader: fn -> %{inv | items: []} end, selected: []}}
    )

    assert {:error, :review_expired_or_stale} = EvidenceReview.inspect_attempt(review, 18)
  end
end
