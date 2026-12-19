for f <- ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner phase4b/decision),
    do: Code.require_file("../../scripts/#{f}.ex", __DIR__)

defmodule DevilsDictionary.PrivateDecisionTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.PrivatePilot
  alias PrivatePilot.Decision
  alias DevilsDictionary.Curation.{Evidence, Runtime.EvidencePacket}

  setup do
    now = ~U[2026-12-01 00:00:00Z]

    items =
      for {kind, i} <-
            Enum.with_index(
              ~w(definition example example example quotation quotation crowd visual)
            ) do
        Evidence.project(
          %{
            "candidate_id" => "c#{i}",
            "revision" => %{"id" => i},
            "source" => "wiktionary",
            "kind" => kind,
            "status" => "ok",
            "source_url" => "https://example.org/item",
            "attribution" => "Fixture",
            "meaning_ids" => ["m"],
            "observed_at" => "2026-01-01T00:00:00Z",
            "expires_at" => "2026-12-02T00:00:00Z",
            "permitted_use" => %{"display" => true, "model_input" => true}
          },
          %{"body" => "Sample passage #{i}."},
          [["body"]]
        )
      end

    inv = %{
      items: items,
      target: %{"word" => "mercy", "language" => "en", "fixed_lead_id" => "lead"},
      meanings: [%{"meaning_id" => "m", "label" => "mercy"}],
      provider_statuses: []
    }

    {:ok, f} = EvidencePacket.build(inv, now: now)

    choices =
      for item <- items,
          do: %{
            "candidate_id" => item["candidate_id"],
            "meaning_id" => "m",
            "relation" => "literal",
            "evidence_ids" => [hd(item["spans"])["evidence_id"]],
            "reason" => "This shows a common use of mercy."
          }

    %{now: now, f: f, inv: inv, rows: choices}
  end

  defp vote([]), do: %{"decision" => "abstain", "selected" => []}
  defp vote(rows), do: %{"decision" => "select", "selected" => rows}

  defp panel(ctx, n) do
    Map.new(Enum.with_index(PrivatePilot.names()), fn {s, i} ->
      {s, vote(if(i < n, do: Enum.take(ctx.rows, 3), else: []))}
    end)
  end

  test "four and five count, three does not, abstention and absence differ", c do
    for n <- [4, 5] do
      assert {:ok, %{status: :consensus, selected: ids, ballots: b}} =
               Decision.decide(panel(c, n), c.f, c.inv, c.now)

      assert length(ids) == 3
      assert map_size(b) == 5
    end

    assert {:ok, %{status: :no_consensus, selected: [], receipt: r}} =
             Decision.decide(panel(c, 3), c.f, c.inv, c.now)

    assert Enum.all?(r, &(&1.status == :proposed))

    assert {:error, :incomplete_panel} =
             Decision.decide(Map.delete(panel(c, 5), "bierce"), c.f, c.inv, c.now)

    assert {:error, :incomplete_panel} =
             Decision.decide(Map.put(panel(c, 5), "generic-editor", vote([])), c.f, c.inv, c.now)
  end

  test "oversized, duplicated, misattributed and fabricated choices fail", c do
    a = hd(c.rows)

    for rows <- [
          c.rows,
          [a, a],
          [%{a | "reason" => "This says “unseen text”."}],
          [%{a | "relation" => "reported_event"}],
          [%{a | "candidate_id" => "lead"}],
          [%{a | "evidence_ids" => ["unknown"]}],
          [%{a | "meaning_id" => "other"}]
        ] do
      assert {:error, _} = Decision.validate(vote(rows), c.f, c.inv, c.now)
    end
  end

  test "rights and expiry override unanimous ballots at commit", c do
    assert {:error, :packet_stale} =
             Decision.decide(panel(c, 5), c.f, c.inv, DateTime.add(c.now, 1, :day))

    [item | rest] = c.inv.items
    withdrawn = %{c.inv | items: [put_in(item, ["permitted_use", "display"], false) | rest]}
    assert {:error, :packet_stale} = Decision.decide(panel(c, 5), c.f, withdrawn, c.now)
  end

  test "section cap preserves overflow in receipt", c do
    b = Map.new(PrivatePilot.names(), &{&1, vote(Enum.take(c.rows, 6))})
    assert {:ok, r} = Decision.decide(b, c.f, c.inv, c.now)
    assert length(r.selected) == 5
    assert Enum.count(r.receipt, &(&1.status == :section_cap)) == 1
  end

  test "seven qualified choices stop at six, with five votes before four", c do
    choices = List.delete_at(c.rows, 3)

    b =
      Map.new(Enum.with_index(PrivatePilot.names()), fn {s, i} ->
        {s, vote(List.delete_at(choices, i))}
      end)

    assert {:ok, r} = Decision.decide(b, c.f, c.inv, c.now)
    assert length(r.selected) == 6
    assert hd(r.selected) in ["c6", "c7"]
    assert List.last(r.receipt).status == :page_cap
  end

  test "a product or institution name alone is insufficient" do
    refute Decision.ordinary_usage?("Plump Ambition Lip Oil", "ambition")
    refute Decision.ordinary_usage?("Royal Courts of Justice", "justice")
    refute Decision.ordinary_usage?("injustice", "justice")
    assert Decision.ordinary_usage?("Her ambition was to become a doctor.", "ambition")
  end

  test "compact keys resolve only within a frozen packet and preserve hard checks", c do
    alias DevilsDictionary.Curation.{CompactBallot, EvidenceSelection}
    slots = CompactBallot.schema(c.f)["required"]
    empty = Map.new(slots, &{&1, nil})
    pick = %{"sense" => "M1", "relation" => "literal", "why" => "A useful common meaning."}
    answer = Map.put(empty, "C1", pick)

    check = fn ballot ->
      EvidenceSelection.validate_contract(ballot, c.f, c.inv, c.now, "pilot-v2")
    end

    check3 = fn ballot ->
      EvidenceSelection.validate_contract(ballot, c.f, c.inv, c.now, "pilot-v3")
    end

    bare = put_in(answer, ["C1", "why"], "A useful common meaning")
    assert {:error, _} = check.(bare)
    assert {:ok, [%{"reason" => "A useful common meaning"}]} = check3.(bare)
    assert [] == EvidenceSelection.diagnostics(bare, c.f, c.inv, c.now, "pilot-v3")
    assert [] == EvidenceSelection.punctuation_flags("pilot-v3", "A useful common meaning.")

    assert {:error, _} =
             EvidenceSelection.validate_contract(
               bare,
               c.f,
               c.inv,
               DateTime.add(c.now, 172_800),
               "pilot-v3"
             )

    assert {:error, _} = check3.(put_in(bare, ["C1", "why"], "The “fabricated” claim"))
    assert {:ok, []} = check.(empty)
    assert {:ok, [row]} = check.(answer)
    first = hd(c.f.packet["candidates"])
    assert row["candidate_id"] == first["candidate_id"]
    assert row["evidence_ids"] == Enum.map(first["spans"], & &1["evidence_id"])

    for bad <- [
          Map.delete(answer, "C2"),
          Map.put(answer, "C0", nil),
          Map.new(slots, &{&1, pick}),
          put_in(answer, ["C1", "sense"], "M0"),
          put_in(answer, ["C1", "why"], String.duplicate("x", 120) <> "."),
          put_in(answer, ["C1", "why"], "The “fabricated” claim."),
          put_in(answer, ["C1", "relation"], "reported_event")
        ] do
      assert {:error, _} = check.(bad)
      assert {:error, _} = check3.(bad)
    end
  end
end
