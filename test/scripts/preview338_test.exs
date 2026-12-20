for path <- ~w(phase4b/offline337 phase338/packet phase338/flow phase338/reader),
    do: Code.require_file("../../scripts/#{path}.ex", __DIR__)

defmodule DevilsDictionary.Preview338Test do
  use DevilsDictionary.DataCase, async: false
  alias DevilsDictionary.Preview338.{Flow, Packet}
  alias DevilsDictionary.Curation.{Refresh, Composition}
  alias DevilsDictionary.Curation.Runtime.{Attempt, LedgerEntry}
  alias DevilsDictionary.RefreshFixtures, as: F

  setup do
    old = Application.fetch_env(:devils_dictionary, :curation_pilot_pages)

    on_exit(fn ->
      Application.delete_env(:devils_dictionary, :preview_338)

      case old do
        {:ok, v} -> Application.put_env(:devils_dictionary, :curation_pilot_pages, v)
        _ -> Application.delete_env(:devils_dictionary, :curation_pilot_pages)
      end
    end)

    Flow.install!()
    :ok
  end

  test "cold visit, independent votes, coalescing and no publication" do
    assert {:queued, _} = Flow.visit()
    Flow.visit()
    assert %{success: 1} = F.drain!()
    assert {:ready, d} = Flow.visit()
    assert length(d.edition["trace"]) == 6
    assert length(d.result.panel.selected) == 4
    refute "e" in d.result.panel.selected
    assert Enum.any?(d.result.panel.receipt, &(&1.votes == 4))
    assert Repo.aggregate(Attempt, :count) == 6
    assert Repo.aggregate(LedgerEntry, :count) == 18
    refute Repo.get!(Composition, Flow.state()["composition"]).current_published_version_id
    assert %{success: 0} = F.drain!()
  end

  defp claim(t) do
    row =
      Repo.get_by!(DevilsDictionary.Curation.RefreshState,
        composition_id: Flow.state()["composition"]
      )

    {:ok, claim} = Refresh.claim(row.id, row.refresh_generation, now: t)
    claim
  end

  test "frozen evaluation keeps objections, 3/5, missing and unsupported choices out" do
    {:queued, p} = Flow.visit()
    b = Map.new(Flow.state()["bindings"], fn item -> {item["seat"], Packet.ballot(item, p)} end)
    {:ok, r} = Packet.decide(p, b, DateTime.utc_now())
    assert "a" in r.panel.selected
    assert Enum.any?(r.panel.seats["bierce"].rows, &(&1.id == "a" and &1.decision == "no"))

    b3 =
      Map.update!(b, "hitchens", fn rows ->
        Enum.map(rows, fn row ->
          if row["id"] == "a",
            do: Map.merge(row, %{"vote" => "abstain", "reason" => "unclear", "facts" => nil}),
            else: row
        end)
      end)

    {:ok, r3} = Packet.decide(p, b3, DateTime.utc_now())
    refute "a" in r3.panel.selected
    assert {:error, :blocked} = Packet.decide(p, Map.delete(b, "bierce"), DateTime.utc_now())
    forged = put_in(b, ["voltaire", Access.at(0), "facts", "claim"], "fiction")
    assert {:error, :blocked} = Packet.decide(p, forged, DateTime.utc_now())
  end

  test "provider barrier and cooldown coalesce into exactly one successor" do
    t = DateTime.utc_now()
    Flow.visit(t)
    F.drain!()
    events = [{15, 1}, {31, 2}, {40, 3}]

    for seconds <- [30, 45, 89] do
      Flow.arrivals(seconds, events, DateTime.add(t, seconds))
      assert {:ready, _} = Flow.visit()
    end

    assert Repo.aggregate(Attempt, :count) == 6
    Flow.arrivals(90, events, DateTime.add(t, 90))
    assert {:queued, _} = Flow.visit()
    Flow.arrivals(91, events, DateTime.add(t, 91))
    assert %{success: 1} = F.drain!()
    assert {:ready, %{edition: %{"revision" => 3}}} = Flow.visit()
    assert Repo.aggregate(Attempt, :count) == 12
  end

  test "a crash after dispatch cannot replay an ambiguous seat" do
    t = DateTime.utc_now()
    Flow.visit(t)
    c = claim(t)
    assert catch_throw(Flow.run(c, t, fn {:dispatch, _} -> throw(:lost) end)) == :lost
    assert {:error, :deferred} = Flow.run(c, t)
    assert [%{state: :dispatched}] = Repo.all(Attempt)
    assert is_nil(Flow.state()["edition"])
  end

  test "a depleted day defers and only outstanding seats run after UTC reset" do
    t = ~U[2026-10-04 10:00:00.000000Z]
    Flow.visit(t)
    Flow.change(&Map.put(&1, "limit", 180), t)
    assert {:error, :deferred} = Flow.run(claim(t), t)
    n = Repo.aggregate(Attempt, :count)
    assert n > 0 and n < 6
    tomorrow = DateTime.add(t, 1, :day)
    assert {:queued, _} = Flow.visit(tomorrow)
    assert {:ok, _} = Flow.run(claim(tomorrow), tomorrow)
    assert Repo.aggregate(Attempt, :count) == 6
    assert Repo.aggregate(LedgerEntry, :count) == 18
  end

  test "no replacement for a disabled model, no approval on owner hold or veto" do
    Flow.visit()

    for {k, v} <- [{"disabled", ["reed"]}, {"hold", true}, {"veto", true}] do
      Flow.change(&Map.put(&1, k, v))
      assert {:blocked, nil} = Flow.visit()
      Flow.change(&Map.put(&1, k, if(k == "disabled", do: [], else: false)))
    end

    assert Repo.aggregate(Attempt, :count) == 0
  end

  test "withdrawal before the fenced write prevents acceptance" do
    t = DateTime.utc_now()
    Flow.visit(t)

    assert {:error, :stale} =
             Flow.run(claim(t), t, fn
               :commit -> Flow.change(&Map.put(&1, "withdrawn", ["a"]))
               _ -> :ok
             end)

    assert {:blocked, nil} = Flow.view()
    assert is_nil(Flow.state()["edition"])
  end

  test "expiry before acceptance and withdrawal after acceptance fail closed" do
    t = DateTime.utc_now()
    Flow.visit(t)
    F.drain!()
    assert {:ready, _} = Flow.view()
    assert {:blocked, nil} = Flow.view(DateTime.add(t, 31, :day))
    Flow.change(&Map.put(&1, "withdrawn", ["b"]))
    assert {:blocked, nil} = Flow.view()
  end

  defp request(route, host \\ "127.0.0.1") do
    conn = Plug.Test.conn(:get, "/serendipity/" <> route)

    DevilsDictionary.Preview338.Reader.call(
      %{conn | port: 4611, host: host, remote_ip: {127, 0, 0, 1}},
      %{stop: "/dev/null/stop", order: [2, 0, 1], worker: self()}
    )
  end

  test "loopback only, all 25 decisions visible and blind comparison hides identities" do
    assert request("curated", "untrusted.test").status == 403
    refute Flow.state()
    assert request("curated").status == 200
    assert_received :drain
    F.drain!()
    html = fn route -> request(route).resp_body |> LazyHTML.from_document() end
    assert length(LazyHTML.query(html.("decisions"), ".ballot") |> Enum.to_list()) == 25
    assert length(Enum.to_list(LazyHTML.query(html.("sources"), "article"))) == 5
    assert length(Enum.to_list(LazyHTML.query(html.("curated"), ".vote"))) == 3
    comp = html.("compare")
    assert length(Enum.to_list(LazyHTML.query(comp, "article"))) == 3
    refute LazyHTML.text(comp) =~ ~r/Voltaire|generic-editor|atlas|reed|receipt [0-9]/i
    assert Repo.aggregate(Attempt, :count) == 6
  end

  test "expiry at final fence blocks an otherwise complete edition" do
    t = DateTime.utc_now()
    Flow.visit(t)

    Flow.change(
      &Map.put(&1, "expiry", DateTime.to_iso8601(DateTime.add(t, 105, :millisecond))),
      t
    )

    assert {:error, :stale} = Flow.run(claim(t), t)
    assert is_nil(Flow.state()["edition"])
  end

  test "concurrent cold requests share one queue entry" do
    results =
      1..4 |> Task.async_stream(fn _ -> Flow.visit() end, timeout: 15000) |> Enum.to_list()

    assert Enum.all?(results, &match?({:ok, {:queued, _}}, &1))
    assert %{success: 1} = F.drain!()
    assert Repo.aggregate(Attempt, :count) == 6
  end

  test "a substituted receipt or stale binding cannot be displayed" do
    Flow.visit()
    F.drain!()
    assert {:ready, _} = Flow.view()
    s = Flow.state()
    forged = put_in(s, ["edition", "trace", Access.at(1), "id"], hd(s["edition"]["trace"])["id"])
    Repo.query!("UPDATE fixture338 SET body=$1", [forged])
    assert {:blocked, nil} = Flow.view()
  end
end
