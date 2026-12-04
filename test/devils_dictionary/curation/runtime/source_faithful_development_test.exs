defmodule DevilsDictionary.Curation.Runtime.SourceFaithfulDevelopmentTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.{EvidenceSelection, Digest}

  alias DevilsDictionary.Curation.Runtime.{
    DevelopmentEvidence,
    DevelopmentCapture,
    EvidencePacket
  }

  test "five predeclared source families include four positive cases and real lexical abstention" do
    cases = DevelopmentEvidence.cases()
    assert length(cases) == 5

    assert Enum.sort(Enum.map(cases, & &1["word"])) ==
             ~w(accusation patience population poverty war)

    assert Enum.count(cases, &(&1["expected"] == "select")) == 4

    for spec <- cases do
      {:ok, inv} = DevelopmentEvidence.inventory(spec["word"])
      {:ok, packet} = EvidencePacket.build(inv, now: DateTime.utc_now())
      assert :ok == EvidencePacket.verify(packet, inv, DateTime.utc_now())

      if id = spec["required_candidate"],
        do: assert(Enum.any?(packet.packet["candidates"], &(&1["candidate_id"] == id)))

      refute Jason.encode!(EvidencePacket.messages(packet)) =~ spec["facts"]
    end

    assert {:error, :unknown_development_case} =
             DevelopmentEvidence.inventory("unseen-panel-case")
  end

  test "repair comparison preserves five regression inventories and adds five declared source cases" do
    alias DevilsDictionary.Curation.Runtime.RepairEvidence
    cases = RepairEvidence.cases()
    assert length(cases) == 10

    for spec <- DevelopmentEvidence.cases() do
      assert RepairEvidence.inventory(spec["word"]) == DevelopmentEvidence.inventory(spec["word"])
    end

    assert Enum.count(cases, &(&1["expected"] == "abstain")) == 2

    for spec <- cases do
      {:ok, inv} = RepairEvidence.inventory(spec["word"])
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      assert :ok == EvidencePacket.verify(frozen, inv, DateTime.utc_now())

      if id = spec["required_candidate"],
        do: assert(Enum.any?(frozen.packet["candidates"], &(&1["candidate_id"] == id)))

      refute Jason.encode!(EvidencePacket.messages(frozen)) =~ spec["facts"]

      response = %{
        "message" => %{"content" => "{unfinished", "thinking" => "secret"},
        "done_reason" => "length"
      }

      assert {:ok, captured} =
               DevelopmentCapture.capture(frozen, response, 1000, RepairEvidence.version())

      assert captured.dataset_hash == RepairEvidence.hash()
      refute inspect(captured) =~ "secret"

      assert {:error, :capture_not_authorized} =
               DevelopmentCapture.capture(frozen, response, 1000, "caller-policy")
    end

    {:ok, inv} = RepairEvidence.inventory("desire")
    {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())

    assert {:error, :capture_not_authorized} =
             DevelopmentCapture.capture(frozen, %{"message" => %{"content" => "{}"}}, 1000)
  end

  test "independently budgeted repair pairs counterbalance both first-arm positions" do
    alias DevilsDictionary.Curation.Runtime.{Compare, RepairEvidence}

    orders =
      for index <- 0..9,
          do: Compare.evidence_order([:current, :repaired], RepairEvidence.pair_seed(index), 0)

    assert Enum.count(orders, &(hd(&1) == :current)) == 5
    assert Enum.count(orders, &(hd(&1) == :repaired)) == 5
    assert Enum.all?(Enum.chunk_every(orders, 2), fn [a, b] -> a == Enum.reverse(b) end)
  end

  test "v10 changes guidance, not schema, output bounds or independent validation" do
    {:ok, inv} = DevelopmentEvidence.inventory("war")
    {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())

    assert EvidenceSelection.schema(frozen, "evidence-selection-v9") ==
             EvidenceSelection.schema(frozen, "evidence-selection-v10")

    {:ok, dossier} = DevilsDictionary.Curation.Agents.PanelDossiers.fetch("voltaire")

    old =
      DevilsDictionary.Curation.Runtime.evidence_messages(
        frozen,
        dossier,
        "evidence-selection-v9"
      )

    new =
      DevilsDictionary.Curation.Runtime.evidence_messages(
        frozen,
        dossier,
        "evidence-selection-v10"
      )

    assert List.last(old) == List.last(new)
    refute hd(old).content == hd(new).content
    assert hd(new).content =~ "SOURCE GENRE and ATTRIBUTION"
    assert hd(new).content =~ "ESTIMATES AND UNCERTAINTY"
    c = Enum.find(frozen.packet["candidates"], &(&1["candidate_id"] == "development:war:passage"))

    choice = %{
      "candidate_id" => c["candidate_id"],
      "meaning_id" => hd(c["meaning_ids"]),
      "evidence_ids" => Enum.map(c["spans"], & &1["evidence_id"]),
      "relation" => "editorial_analogy",
      "reason" => "A sentence left unfinished because"
    }

    for contract <- ~w(evidence-selection-v9 evidence-selection-v10) do
      assert {:error, :invalid_selection} =
               EvidenceSelection.validate_contract(
                 %{"decision" => "select", "selected" => [choice]},
                 frozen,
                 inv,
                 DateTime.utc_now(),
                 contract
               )
    end
  end

  test "first final message capture retains malformed output but never hidden reasoning" do
    {:ok, inv} = DevelopmentEvidence.inventory("population")
    {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())

    response = %{
      "message" => %{"content" => "{unfinished", "thinking" => "PRIVATE HIDDEN REASONING"},
      "done_reason" => "length"
    }

    assert {:ok, captured} = DevelopmentCapture.capture(frozen, response, 1000)
    assert captured.unvalidated_final_message == "{unfinished"
    assert captured.generation_stop == "length"
    refute inspect(captured) =~ "PRIVATE HIDDEN REASONING"
    assert captured.dataset_hash == DevelopmentEvidence.hash()
    assert {:error, :capture_not_authorized} = DevelopmentCapture.capture(frozen, response, 2)
  end

  test "caller-labelled licenses, changed payloads and expiry cannot authorize capture" do
    {:ok, inv} = DevelopmentEvidence.inventory("population")
    [first | rest] = inv.items
    altered = %{inv | items: [Map.put(first, "source", "other-provider") | rest]}
    {:ok, frozen} = EvidencePacket.build(altered, now: DateTime.utc_now())
    response = %{"message" => %{"content" => "{}"}}
    assert {:error, :capture_not_authorized} = DevelopmentCapture.capture(frozen, response, 1000)

    expired =
      put_in(
        frozen,
        [:packet, "candidates"],
        Enum.map(frozen.packet["candidates"], &Map.put(&1, "expires_at", "2020-01-01T00:00:00Z"))
      )

    expired = %{expired | hash: Digest.term(expired.packet)}
    assert {:error, :capture_not_authorized} = DevelopmentCapture.capture(expired, response, 1000)
  end
end
