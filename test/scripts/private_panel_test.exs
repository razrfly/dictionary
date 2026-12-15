for file <- ~w(offline panel queue page),
    do: Code.require_file("../../scripts/phase5a/#{file}.ex", __DIR__)

defmodule DevilsDictionary.PrivatePanelTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.PrivatePanel, as: Panel
  alias Panel.{Benchmark, Queue, Page}
  import Plug.Test
  import Plug.Conn

  defp ballots do
    Enum.map(Panel.seats(), &Panel.ballot(&1, Panel.packet()))
  end

  test "fixed seats on one packet, 4 passes, 3 fails, dissent and abstention survive" do
    run = Panel.decide(Panel.packet(), ballots())
    assert [%{id: "A"}] = run.selected
    assert run.counts == %{"A" => 4, "B" => 3, "C" => 2}
    assert [a, b, c] = List.last(run.ballots).votes
    assert [:abstain, :yes, :abstain] == [a.decision, b.decision, c.decision]
    assert Enum.at(run.ballots, 1).votes |> Enum.at(1) |> Map.fetch!(:decision) == :no
    assert length(Enum.uniq(Panel.pilot())) == 25
    assert Enum.all?(Panel.manifest(), &(&1.cohort == :development and not &1.holdout_eligible))
  end

  test "missing, duplicate, stale and invalid responses fail closed" do
    [first | rest] = all = ballots()

    for bad <- [
          rest,
          [hd(rest) | rest],
          [%{first | packet: "stale"} | rest],
          [%{first | votes: []} | rest]
        ] do
      assert :invalid == Panel.decide(Panel.packet(), bad)
    end

    assert :invalid == Panel.decide(%{Panel.packet() | sources: []}, all)
  end

  defp queue(opts \\ []), do: start_supervised!({Queue, opts})
  defp settled(pid, n \\ 100)
  defp settled(_, 0), do: flunk("job still pending")

  defp settled(pid, n) do
    case :sys.get_state(pid) do
      %{job: nil} = s ->
        s

      _ ->
        Process.sleep(5)
        settled(pid, n - 1)
    end
  end

  test "concurrent visits coalesce, unchanged checks are free and explicit refresh is bounded" do
    pid = queue(cap: 10)
    1..20 |> Task.async_stream(fn _ -> Queue.visit(pid) end) |> Stream.run()
    assert %{spent: 5, edition: edition} = settled(pid)
    assert Queue.visit(pid).spent == 5
    Queue.visit(pid, :refresh)
    assert %{status: :unchanged, edition: ^edition, spent: 10} = settled(pid)
    assert Queue.visit(pid, :refresh).status == :deferred
  end

  defp await_runs(pid, count, n \\ 100)
  defp await_runs(_, _, 0), do: flunk("expected an assessment")

  defp await_runs(pid, count, n) do
    state = :sys.get_state(pid)

    if length(state.history) >= count do
      state
    else
      Process.sleep(5)
      await_runs(pid, count, n - 1)
    end
  end

  test "an outstanding provider can complete within the barrier without a second run" do
    pid = queue(source: :outstanding)
    assert Queue.visit(pid).status == :collecting
    assert Queue.visit(pid, :refresh).spent == 0
    assert Queue.late_source(pid) == :included
    assert %{spent: 5, edition: %{packet: packet}} = settled(pid)
    assert packet == Panel.packet(:late)
  end

  test "timeout releases the slot without creating a partial edition" do
    pid = queue(timeout: 10, adapter: fn _, _ -> Process.sleep(:infinity) end)
    Queue.visit(pid)
    assert %{status: :failed, job: nil, edition: nil, spent: 5} = settled(pid)
  end

  test "one late observation triggers one new packet and no extra edition" do
    pid = queue(source: :outstanding, barrier: 0, cooldown: 5)
    Queue.visit(pid)
    edition = await_runs(pid, 1).edition
    assert :scheduled == Queue.late_source(pid)
    assert :coalesced == Queue.late_source(pid)
    await_runs(pid, 2)
    assert %{history: [latest, ^edition], spent: 10, edition: ^edition} = settled(pid)
    assert latest.packet == Panel.packet(:late)
    assert latest.outcome == :unchanged
    assert :coalesced == Queue.late_source(pid)
    assert Queue.visit(pid).spent == 10
  end

  test "three supporters leave an empty, completed assessment" do
    pid =
      queue(
        adapter: fn name, p ->
          b = Panel.ballot(name, p)

          if name == "Bierce",
            do: %{b | votes: Enum.map(b.votes, &%{&1 | decision: :no, reason: "Already clear."})},
            else: b
        end
      )

    Queue.visit(pid)
    assert %{status: :no_consensus, edition: nil} = settled(pid)
    assert Queue.visit(pid).spent == 5
  end

  test "worker loss charges once, retains prior edition and backs off" do
    {:ok, flag} = Agent.start_link(fn -> false end)

    pid =
      queue(
        adapter: fn name, p ->
          if Agent.get(flag, & &1), do: exit(:offline)
          Panel.ballot(name, p)
        end
      )

    Queue.visit(pid)
    edition = settled(pid).edition
    Agent.update(flag, fn _ -> true end)
    Queue.visit(pid, :refresh)
    assert %{status: :failed, edition: ^edition} = settled(pid)
    assert Queue.visit(pid, :refresh).spent == 10
  end

  test "failed first attempt recovers on next eligible visit" do
    {:ok, flag} = Agent.start_link(fn -> true end)

    pid =
      queue(
        backoff: 0,
        adapter: fn name, p ->
          if Agent.get_and_update(flag, &{&1, false}), do: exit(:offline)
          Panel.ballot(name, p)
        end
      )

    Queue.visit(pid)
    assert settled(pid).status == :failed
    Queue.visit(pid)
    assert %{status: :complete, spent: 10} = settled(pid)
  end

  test "measurements distinguish unrated from rejection" do
    pid = queue()
    Queue.visit(pid)
    report = Benchmark.report(settled(pid).edition, %{"Panel" => %{human_acceptance: 0}})
    assert report.panel.human_acceptance == %{value: 0, n: 1}
    assert report.panel.factual_support == %{value: nil, n: 0}
    assert report.distinct_slates == 3
    assert report.accepted == 1
    assert report.proposed == 9
    assert List.last(report.seats).abstentions == 2
    assert Enum.all?(report.seats, &(&1.worker_bytes > 0))
  end

  test "loopback opens without login and only same-origin requests can refresh" do
    pid = queue()
    get = conn(:get, "http://127.0.0.1:4585/nepotism")
    assert Page.call(%{get | remote_ip: {10, 0, 0, 1}}, pid).status == 404
    assert Page.call(%{get | host: "other"}, pid).status == 404
    assert Page.call(%{get | method: "POST"}, pid).status == 403
    assert Queue.snapshot(pid).spent == 0
    response = Page.call(get, pid)
    assert response.status == 200
    assert get_resp_header(response, "www-authenticate") == []
    assert get_resp_header(response, "cache-control") == ["private, no-store"]
    assert response.resp_body =~ "TEST FIXTURES"
    assert response.resp_body =~ "waived"
    settled(pid)
    body = Page.call(get, pid).resp_body

    for label <- Panel.seats() ++ ["4/5", "3/5", "below threshold", "abstain"],
        do: assert(body =~ label)

    assert Page.call(
             put_req_header(%{get | method: "POST"}, "origin", "http://127.0.0.1:4585"),
             pid
           ).status == 303
  end

  defp envelope(id, source, kind, meaning) do
    attrs = %{
      "candidate_id" => id,
      "revision" => %{"id" => id},
      "source" => source,
      "kind" => kind,
      "status" => "ok",
      "source_url" => "https://example.org/corpus",
      "attribution" => "Test source",
      "meaning_ids" => [meaning],
      "observed_at" => "2026-01-01T00:00:00Z",
      "permitted_use" => %{"display" => true, "model_input" => true}
    }

    DevilsDictionary.Curation.Evidence.project(attrs, %{"body" => "text #{id}"}, [["body"]])
  end

  defp corpus do
    [
      envelope("lead", "bierce", "definition", "lexeme:1")
      | for(
          n <- 1..5,
          do:
            envelope(
              "id-#{n}",
              "wiktionary",
              if(n <= 3, do: "quotation", else: "definition"),
              "sense_revision:#{n}"
            )
        )
    ]
  end

  defp freeze(items) do
    Panel.Offline.freeze(
      items,
      "lead",
      Enum.map(corpus(), &hd(&1["meaning_ids"])),
      DateTime.utc_now()
    )
  end

  defp unanimous(packet) do
    for name <- Panel.seats() do
      b = Panel.ballot(name, packet)
      %{b | votes: Enum.map(b.votes, &%{&1 | decision: :yes, reason: "Synthetic support"})}
    end
  end

  test "offline ballots pin each meaning and span, never select the lead, and enforce section caps" do
    packet = freeze(corpus())
    ballots = unanimous(packet)
    result = Panel.decide(packet, ballots)
    assert Enum.map(result.selected, & &1.id) == ~w(id-1 id-2 id-4)
    refute Map.has_key?(result.counts, "lead")
    assert Enum.all?(Panel.ballot("Voltaire", packet).votes, &(&1.decision == :abstain))
    [first | rest] = ballots

    for bad <- [
          %{meaning: "lexeme:1"},
          %{evidence_id: "other"},
          %{relation: "news"},
          %{id: "lead"}
        ] do
      votes = List.update_at(first.votes, 0, &Map.merge(&1, bad))
      assert :invalid == Panel.decide(packet, [%{first | votes: votes} | rest])
    end

    assert :invalid == Panel.decide(packet, [nil | rest])
    assert :invalid == Panel.decide(%{packet | sources: Enum.reverse(packet.sources)}, ballots)
  end

  test "display and voting eligibility are distinct and expiry vetoes unanimous support" do
    [lead, a, b, c, d, e] = corpus()
    expired = Map.put(a, "expires_at", "2026-01-02T00:00:00Z")
    restricted = put_in(b, ["permitted_use", "display"], false)
    display = put_in(c, ["permitted_use", "model_input"], false)
    packet = freeze([lead, expired, restricted, display, d, e])
    assert [%{id: "id-3"}] = packet.display_only
    assert Enum.map(packet.sources, & &1.id) == ~w(id-4 id-5)
    refute inspect(packet) =~ "text id-1"
    refute inspect(packet) =~ "text id-2"

    for altered <- [
          put_in(d, ["permitted_use", "display"], false),
          Map.put(d, "expires_at", "2026-01-02T00:00:00Z")
        ] do
      invalid =
        update_in(
          packet.sources,
          &List.update_at(&1, 0, fn record -> %{record | envelope: altered} end)
        )

      assert :invalid == Panel.decide(invalid, unanimous(invalid))
    end
  end

  test "a failed seat leaves an ordered attempt receipt without exposing partial selections" do
    pid =
      queue(
        adapter: fn
          "Bierce", _ -> exit(:offline)
          name, p -> Panel.ballot(name, p)
        end
      )

    Queue.visit(pid)
    assert %{status: :failed, edition: nil, history: [failure]} = settled(pid)

    assert failure.attempts == [
             {"Voltaire", :returned},
             {"Hitchens", :returned},
             {"Bierce", :interrupted}
           ]
  end

  test "ineligible frozen records block the page before any output or assessment" do
    packet = freeze(corpus())
    changed = put_in(packet.lead_record.envelope["permitted_use"]["display"], false)
    pid = queue(packet: changed)
    assert Queue.late_source(pid) == :frozen
    conn = Page.call(conn(:get, "http://127.0.0.1:4585/nepotism"), pid)
    assert conn.status == 503
    refute conn.resp_body =~ "text lead"
    assert Queue.snapshot(pid).spent == 0
  end
end
