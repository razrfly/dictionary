defmodule DevilsDictionary.Curation.EvidenceBoundsTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.{EvidencePacket, ContextChecks, ModelConfig}
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F

  test "more than twelve meanings retain the mixed categories and input order cannot change the cut" do
    base = F.inventory()

    defs =
      for n <- 1..30 do
        F.item("d#{n}", "definition", "wiktionary", String.duplicate("🦉é ", 400), %{
          "meaning_ids" => ["meaning:#{n}"]
        })
      end

    meanings =
      for n <- 1..30, do: %{"meaning_id" => "meaning:#{n}", "label" => "Different sense #{n}"}

    inv = %{base | items: defs ++ base.items, meanings: meanings ++ base.meanings}
    fit = fn messages -> length(Jason.decode!(List.last(messages).content)["candidates"]) <= 4 end
    assert {:ok, a} = EvidencePacket.build(inv, now: F.now(), fits: [fn _ -> true end, fit])

    assert {:ok, b} =
             EvidencePacket.build(
               %{inv | items: Enum.reverse(inv.items), meanings: Enum.reverse(inv.meanings)},
               now: F.now(),
               fits: [fit, fn _ -> true end]
             )

    assert a.hash == b.hash
    assert length(a.packet["meanings"]) <= 12

    assert Enum.sort(Enum.map(a.packet["candidates"], & &1["kind"])) ==
             ~w(definition news quotation visual)

    assert Enum.any?(a.packet["omitted"], &(&1["reason"] == "meaning_out_of_bound"))
  end

  test "an impossible meaning mix and an absent tokenizer explicitly refuse" do
    inv = F.inventory()

    news =
      F.item("news-many", "news", "fixture", "Exact news passage", %{
        "meaning_ids" => Enum.map(1..12, &"m:#{&1}")
      })

    meanings =
      inv.meanings ++ Enum.map(1..12, &%{"meaning_id" => "m:#{&1}", "label" => "Meaning #{&1}"})

    assert {:error, :insufficient_meaning_budget_for_minimum_mix} =
             EvidencePacket.build(%{inv | items: [hd(inv.items), news], meanings: meanings},
               now: F.now()
             )

    config = %ModelConfig{
      model_name: "unavailable",
      generation: %{"num_ctx" => 8192, "num_predict" => 1024}
    }

    assert {:error, {:context_unavailable, :tokenizer_unavailable}} =
             ContextChecks.prepare(inv, [config],
               now: F.now(),
               format: %{},
               python: "/no/such/tokenizer",
               assets: "/no/assets"
             )
  end

  test "self-consistent hashes cannot authorize malformed locators" do
    inv = F.inventory()
    e = hd(inv.items)

    for locator <- [
          nil,
          %{"path" => [], "start" => 0, "length" => 10},
          %{"path" => ["text"], "start" => -1, "length" => 10},
          %{"path" => ["text"], "start" => 0, "length" => 999}
        ] do
      spans =
        Enum.map(e["spans"], fn span ->
          span
          |> Map.put("locator", locator)
          |> Map.put(
            "evidence_id",
            DevilsDictionary.Curation.Digest.term(%{
              "revision" => e["revision"],
              "locator" => locator
            })
          )
        end)

      changed =
        e
        |> Map.put("spans", spans)
        |> Map.put("evidence_sha256", DevilsDictionary.Curation.Digest.term(spans))

      assert DevilsDictionary.Curation.Evidence.status(changed, ["sense:fixture"], F.now()) ==
               "malformed_evidence"
    end
  end
end
