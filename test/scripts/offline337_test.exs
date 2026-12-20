for f <- ~w(offline337 challenges337),
    do: Code.require_file("../../scripts/phase4b/#{f}.ex", __DIR__)

defmodule DevilsDictionary.Offline337Test do
  use ExUnit.Case, async: true
  alias DevilsDictionary.PrivatePilot.{Offline337, Challenges337}
  alias DevilsDictionary.Curation.Digest
  import Challenges337, only: [fixture: 0, fixture: 2, ballots: 1, now: 0, bind: 1]
  defp run(p, b), do: Offline337.evaluate(p, b, now())
  defp change(b, s, n, f), do: Map.update!(b, s, &List.update_at(&1, n, f))
  defp vote(v), do: &Map.merge(&1, %{"vote" => v, "facts" => nil, "reason" => "unclear"})

  setup do
    p = fixture()
    %{p: p, b: ballots(p)}
  end

  test "four yes qualify, three fail, dissent and explicit abstention are different", %{
    p: p,
    b: b
  } do
    one = change(b, "bierce", 0, vote("no"))
    assert "c0" in run(p, one).panel.selected
    two = change(one, "le-guin", 0, vote("abstain"))
    r = run(p, two)
    refute "c0" in r.panel.selected
    assert hd(r.panel.seats["bierce"].rows).decision == "no"
    assert hd(r.panel.seats["le-guin"].rows).decision == "abstain"
    all = Map.update!(b, "le-guin", &Enum.map(&1, vote("abstain")))
    assert run(p, all).panel.status == :complete
  end

  test "structural errors never become abstentions or erase control", %{p: p, b: b} do
    rows = b["bierce"]

    for invalid <- [
          nil,
          [],
          tl(rows),
          [hd(rows) | rows],
          ["broken" | tl(rows)],
          [%{hd(rows) | "binding" => "wrong"} | tl(rows)]
        ] do
      r = run(p, Map.put(b, "bierce", invalid))
      assert r.panel.status == :incomplete
      assert r.panel.selected == []
      assert length(r.generic.selected) == 5
    end

    assert run(p, Map.delete(b, "generic-editor")).panel.status == :complete
    assert {:error, :roster} = run(p, Map.put(b, "extra", rows))
  end

  test "one bad reason loses only one endorsement, all invalid rows lose seat", %{p: p, b: b} do
    bad = &Map.delete(&1, "reason")
    r = run(p, change(b, "voltaire", 0, bad))
    assert r.panel.status == :complete
    assert Enum.find(r.panel.receipt, &(&1.id == "c0")).votes == 4
    assert run(p, Map.update!(b, "voltaire", &Enum.map(&1, bad))).panel.status == :incomplete
  end

  test "critical failures stop both arms from review without losing diagnostic control", %{
    p: p,
    b: b
  } do
    for f <- [
          &Map.put(&1, "prose", "unreviewed"),
          &put_in(&1, ["facts", "claim"], "wrong"),
          &put_in(&1, ["facts", "relation"], "fact")
        ] do
      r = run(p, change(b, "voltaire", 2, f))
      assert r.stop and not r.eligible_for_review
      assert r.panel.selected == []
      assert r.generic.status == :complete
      refute inspect(r) =~ "\"unreviewed\""
    end

    assert Offline337.evaluate(p, b, ~U[2026-12-02 00:00:00Z]).stop
    assert run(put_in(p, [:items, "c0", "status"], "withdrawn"), b).stop
  end

  test "stable rank, missing ranks last, no lead, duplicates, section and page caps", %{
    p: p,
    b: b
  } do
    reversed = Map.new(b, fn {name, rows} -> {name, Enum.reverse(rows)} end)
    assert run(p, b).panel.receipt == run(p, reversed).panel.receipt
    assert run(p, b).panel.selected == ~w(c0 c1 c2 c3 c4)
    ranked = Map.new(b, fn {s, rows} -> {s, List.update_at(rows, 2, &Map.put(&1, "rank", 1))} end)
    assert hd(run(p, ranked).panel.selected) == "c2"
    assert {:error, :inventory} = run(%{p | lead: "c1"}, b)

    copy =
      DevilsDictionary.Curation.Evidence.project(
        p.items["c3"],
        %{"body" => hd(p.items["c1"]["spans"])["text"]},
        [["body"]]
      )

    dup = bind(put_in(p, [:items, "c3"], copy))
    assert Enum.any?(run(dup, ballots(dup)).panel.receipt, &(&1.disposition == :duplicate))
    big = fixture("size", 8)
    assert length(run(big, ballots(big)).panel.selected) == 6
    small = fixture("thin", 3)
    assert run(small, ballots(small)).thin
  end

  test "a reviewed cross-source usage is invalidated on revision change", %{p: p} do
    other =
      Map.merge(p.items["c4"], %{
        "kind" => "definition",
        "source" => "wordnet",
        "meaning_ids" => ["other"]
      })

    ex = Map.merge(p.items["c1"], %{"source" => "wordnet", "meaning_ids" => ["other"]})
    p = bind(%{p | items: Map.merge(p.items, %{"c1" => ex, "c4" => other})})
    refute "c1" in run(p, ballots(p)).panel.selected
    p = %{p | links: [Digest.term([p.items["c0"], other, ex])]}
    assert "c1" in run(p, ballots(p)).panel.selected

    updated =
      DevilsDictionary.Curation.Evidence.project(
        put_in(other, ["revision", "id"], 999),
        %{"body" => hd(other["spans"])["text"]},
        [["body"]]
      )

    changed = bind(put_in(p, [:items, "c4"], updated))
    refute run(changed, ballots(changed)).stop
    refute "c1" in run(changed, ballots(changed)).panel.selected
  end

  test "equal packets and hard context limits before dispatch", %{p: p, b: b} do
    m =
      Map.new(b, fn {s, _} ->
        {s, %{ids: Map.keys(p.items), input: 80, output: 20, limit: 100}}
      end)

    assert :ok = Offline337.preflight(p, m)
    assert {:error, :context} = Offline337.preflight(p, put_in(m, ["bierce", :limit], 99))
    assert {:error, :unequal_inventory} = Offline337.preflight(p, put_in(m, ["bierce", :ids], []))
  end

  test "generated cases never count as independent qualification" do
    r = Challenges337.run()
    assert r.valid_ballots == 500 and r.intact == 100 and r.independent_human_cases == 0
    assert r.decoys.opportunities_per_seat == 20
    assert r.decoys.always_yes_errors == 100
    assert r.decoys.selective_errors == 0
    assert r.decoys.identical_editions == 20
    assert map_size(r.mutations) == 6
    assert Enum.all?(r.mutations, fn {_, m} -> m.n == 50 and m.misses == 0 end)
  end

  test "dictionary priority is frozen and a cap cannot hide indiscriminate votes", %{p: p, b: b} do
    assert {:ok, ^p} = Offline337.prepare(p, Enum.reverse(Map.keys(p.items)), now())
    assert {:error, :inventory} = Offline337.prepare(p, ["c0"], now())

    assert {:error, :missing_definition} =
             Offline337.prepare(p, Map.keys(p.items), ~U[2026-12-03 00:00:00Z])

    changed = change(b, "voltaire", 3, vote("no"))
    stats = Offline337.selectivity(run(p, changed).panel, %{"c3" => :critical, "c1" => :accept})
    assert stats["bierce"].all_yes and stats["bierce"].critical == 1
    assert stats["voltaire"].rejected == 1 and stats["voltaire"].missed == 0
    refute stats["voltaire"].all_yes
  end

  test "median rank breaks ties before stable id and unanimous votes cannot override section cap",
       %{p: p, b: b} do
    seats = Offline337.seats()

    ranked =
      Enum.zip(seats, [1, 1, 1, 20, 20])
      |> Enum.reduce(b, fn {name, n}, acc ->
        acc
        |> change(name, 1, &Map.put(&1, "rank", n))
        |> change(name, 2, &Map.put(&1, "rank", 2))
      end)

    assert hd(run(p, ranked).panel.selected) == "c1"
    capped = bind(put_in(p, [:items, "c4", "kind"], "example"))
    r = run(capped, ballots(capped))
    assert List.last(r.panel.receipt).disposition == :section_cap
    assert r.plain == "c0"
  end
end
