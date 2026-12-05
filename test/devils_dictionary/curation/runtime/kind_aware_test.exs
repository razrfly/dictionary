defmodule DevilsDictionary.Curation.Runtime.KindAwareTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.EvidenceSelection
  alias DevilsDictionary.Curation.Runtime.{RepairEvidence, EvidencePacket}
  alias DevilsDictionary.Curation.Agents.PanelDossiers
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F

  defp choices(schema),
    do: get_in(hd(schema["oneOf"]), ["properties", "selected", "items", "oneOf"])

  test "only relation enums change; historical schemas, guidance and source evidence stay frozen" do
    for spec <- RepairEvidence.cases() do
      {:ok, inv} = RepairEvidence.inventory(spec["word"])
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      old = EvidenceSelection.schema(frozen, "evidence-selection-v12")
      new = EvidenceSelection.schema(frozen, "evidence-selection-v13")
      assert old == EvidenceSelection.schema(frozen, "evidence-selection-v10")

      restored =
        Enum.zip(choices(new), choices(old))
        |> Enum.map(fn {n, o} ->
          put_in(n, ["properties", "relation"], o["properties"]["relation"])
        end)

      assert put_in(
               new,
               ["oneOf", Access.at(0), "properties", "selected", "items", "oneOf"],
               restored
             ) == old

      {:ok, dossier} = PanelDossiers.fetch(spec["persona"])

      assert DevilsDictionary.Curation.Runtime.evidence_messages(
               frozen,
               dossier,
               "evidence-selection-v13"
             ) ==
               DevilsDictionary.Curation.Runtime.evidence_messages(
                 frozen,
                 dossier,
                 "evidence-selection-v12"
               )
    end

    assert EvidenceSelection.schema(%{"candidates" => []}, "evidence-selection-v13") ==
             EvidenceSelection.schema(%{"candidates" => []}, "evidence-selection-v10")
  end

  test "news retains reported events; every other material kind excludes it without weakening validation" do
    inv = F.inventory()
    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    schemas = choices(EvidenceSelection.schema(frozen, "evidence-selection-v13"))
    assert Enum.any?(frozen.packet["candidates"], &(&1["kind"] == "news"))
    assert Enum.any?(frozen.packet["candidates"], &(&1["kind"] != "news"))

    for {candidate, schema} <- Enum.zip(frozen.packet["candidates"], schemas),
        relation <- ~w(literal reported_event editorial_analogy) do
      row = %{
        "candidate_id" => candidate["candidate_id"],
        "meaning_id" => hd(candidate["meaning_ids"]),
        "evidence_ids" => [hd(candidate["spans"])["evidence_id"]],
        "relation" => relation,
        "reason" => "Synthetic contract fixture."
      }

      ballot = %{"decision" => "select", "selected" => [row]}
      allowed = relation != "reported_event" or candidate["kind"] == "news"
      assert relation in schema["properties"]["relation"]["enum"] == allowed

      if allowed do
        assert {:ok, _} =
                 EvidenceSelection.validate_contract(
                   ballot,
                   frozen,
                   inv,
                   F.now(),
                   "evidence-selection-v13"
                 )
      else
        assert {:error, :invalid_selection} =
                 EvidenceSelection.validate_contract(
                   ballot,
                   frozen,
                   inv,
                   F.now(),
                   "evidence-selection-v13"
                 )
      end
    end

    assert {:error, :packet_stale} =
             EvidenceSelection.validate_contract(
               %{"decision" => "abstain", "selected" => []},
               frozen,
               inv,
               DateTime.add(F.now(), 86_400),
               "evidence-selection-v13"
             )
  end

  test "all four preserved B relation failures are excluded by new schema and remain failed old observations" do
    report =
      File.read!("docs/operations/evidence/phase4-guidance-only-v1.json") |> Jason.decode!()

    for word <- ~w(accusation poverty earthquake deception) do
      c = Enum.find(report["cases"], &(&1["word"] == word))
      b = Enum.find(c["outputs"], &(&1["arm"] == "B"))
      assert b["execution_outcome"] == "refused"
      original = Jason.decode!(b["first_output"])
      {:ok, inv} = RepairEvidence.inventory(word)
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      schemas = choices(EvidenceSelection.schema(frozen, "evidence-selection-v13"))

      for row <- original["selected"], row["relation"] == "reported_event" do
        schema =
          Enum.find(
            schemas,
            &(hd(&1["properties"]["candidate_id"]["enum"]) == row["candidate_id"])
          )

        refute row["relation"] in schema["properties"]["relation"]["enum"]
      end

      assert {:error, :invalid_selection} =
               EvidenceSelection.validate_contract(
                 original,
                 frozen,
                 inv,
                 DateTime.utc_now(),
                 "evidence-selection-v13"
               )
    end
  end
end
