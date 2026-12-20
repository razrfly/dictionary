for f <-
      ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner phase4b/cohort phase4b/window phase4b/worker phase4b/decision phase4b/journal phase4b/ratings phase4b/browser phase4b/stage336),
    do: Code.require_file("../../scripts/#{f}.ex", __DIR__)

defmodule DevilsDictionary.PrivatePilotTest do
  use DevilsDictionary.DataCase, async: false
  alias DevilsDictionary.PrivatePilot, as: Pilot
  alias Pilot.Runner
  alias DevilsDictionary.Curation.{Digest, Evidence, Runtime, Agents.PanelDossiers}
  alias Runtime.{ModelConfig, EvidencePacket}

  setup context do
    configs =
      for slug <- Pilot.names() do
        {:ok, d} = PanelDossiers.fetch(slug)

        ref =
          DevilsDictionary.RuntimeFixtures.model_config!(%{
            instruction_version: d["template_version"]
          })

        attrs = Map.drop(Map.from_struct(ref), [:__meta__, :id, :inserted_at])

        Repo.insert!(
          struct!(ModelConfig, %{
            attrs
            | slug: "mock-" <> slug,
              output_contract_version: Map.get(context, :contract, "evidence-selection-v14"),
              config_hash: Digest.term(slug)
          })
        )
      end

    seats = Pilot.bind!(DevilsDictionary.CurationFixtures.account([:contributor]), configs)

    items =
      for id <- ~w(a b) do
        Evidence.project(
          %{
            "candidate_id" => id,
            "revision" => %{"id" => id},
            "source" => "wiktionary",
            "kind" => "definition",
            "status" => "ok",
            "source_url" => "https://example.org/corpus",
            "attribution" => "Test source",
            "meaning_ids" => ["lexeme:1"],
            "observed_at" => "2026-01-01T00:00:00Z",
            "permitted_use" => %{"display" => true, "model_input" => true}
          },
          %{"body" => "private passage " <> id},
          [["body"]]
        )
      end

    inv = %{
      items: items,
      target: %{"word" => "nepotism", "language" => "en", "fixed_lead_id" => "lead"},
      meanings: [%{"meaning_id" => "lexeme:1", "label" => "nepotism"}],
      provider_statuses: []
    }

    {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
    plan = Pilot.seal!(inv, seats, frozen)
    %{inv: inv, plan: plan}
  end

  test "automatic checks suppress unchanged work and replace or withdraw stale generations", %{
    inv: inv
  } do
    alias Pilot.Worker
    Worker.install!()
    check = fn current -> Worker.scan!(["nepotism"], "policy-1", fn _ -> current end) end
    [%{state: "queued", id: id}] = check.(inv)
    assert Worker.claim!(id, "fixture")
    refute Worker.claim!(id, "fixture")
    Worker.finish!(id, "done")

    updated = %{
      inv
      | items: Enum.map(inv.items, &Map.put(&1, "observed_at", "2026-03-01T12:00:00Z"))
    }

    assert [%{state: "done", id: ^id}] = check.(updated)
    refute Worker.fingerprint(inv, "policy-2") == id
    assert [%{state: "queued", id: new_id}] = check.(%{inv | items: tl(inv.items)})
    assert new_id != id
    assert [%{state: "withdrawn"}] = check.(%{inv | items: []})

    assert [[0]] =
             Repo.query!("select count(*) from private_v25_jobs where live and state='done'").rows

    assert [%{state: "unavailable"}] =
             Worker.scan!(["nepotism"], "policy-1", fn _ -> raise "offline" end)

    assert [[0]] = Repo.query!("select count(*) from private_v25_jobs where live").rows
  end

  test "a budget deferral survives an identical scan and becomes runnable at reset", %{inv: inv} do
    alias Pilot.Worker
    Worker.install!()
    {id, "queued"} = Worker.observe!("nepotism", inv, "v")
    Worker.defer_until_reset!()
    {^id, "queued"} = Worker.observe!("nepotism", inv, "v")
    refute Worker.claim!(id, "early")

    [[true]] =
      Repo.query!(
        "SELECT due_at AT TIME ZONE 'UTC'=date_trunc('day',now() AT TIME ZONE 'UTC')+interval '1 day' FROM private_v25_jobs WHERE fingerprint=$1",
        [id]
      ).rows

    Repo.query!("UPDATE private_v25_jobs SET due_at=now() WHERE fingerprint=$1", [id])
    assert Worker.claim!(id, "after-reset")
    refute Worker.claim!(id, "duplicate")
  end

  test "current news requires a valid publication date and expires before reuse", %{inv: inv} do
    alias Pilot.Worker
    now = ~U[2026-12-16 12:00:00Z]

    news =
      hd(inv.items)
      |> Map.merge(%{
        "kind" => "news",
        "source" => "guardian",
        "published_at" => "2026-12-15T00:00:00Z",
        "expires_at" => "2026-12-16T12:00:01Z"
      })

    assert Runner.current_news?(news, now)
    refute Runner.current_news?(news, DateTime.add(now, 1, :second))
    before = %{inv | items: [news]}

    checked = %{
      inv
      | items: [
          Map.merge(news, %{"observation_id" => 43, "expires_at" => "2026-12-17T00:00:00Z"})
        ]
    }

    assert Worker.fingerprint(before, "v") == Worker.fingerprint(checked, "v")
    refute Worker.fingerprint(before, "v") == Worker.fingerprint(%{inv | items: []}, "v")
    restricted = %{inv | items: [put_in(news, ["permitted_use", "model_input"], false)]}
    refute Worker.fingerprint(before, "v") == Worker.fingerprint(restricted, "v")
  end

  test "a crash is recoverable before dispatch and sealed after claim", %{inv: inv} do
    alias Pilot.Worker
    Worker.install!()
    Repo.query!("CREATE TEMP TABLE pilot_events(panel text,event text,data jsonb)")
    {id, "queued"} = Worker.observe!("nepotism", inv, "v")
    assert Worker.claim!(id, "fixture-recovery")
    Worker.recover!()
    assert Worker.claim!(id, "fixture-recovery")

    Repo.query!(
      "INSERT INTO pilot_events(panel,event,data) VALUES ('fixture-recovery','claimed','{}')"
    )

    Worker.recover!()
    assert {^id, "failed"} = Worker.observe!("nepotism", inv, "v")
    refute Worker.claim!(id, "fixture-recovery")
    refute Worker.enough?(6 * Runtime.Endpoint.reservation_ms() + 29_999)
    assert Worker.enough?(6 * Runtime.Endpoint.reservation_ms() + 30_000)
  end

  test "neutral editor is separate from the four-of-five vote", %{inv: inv} do
    yes = %{votes: [%{id: "a", decision: :yes, score: 3}]}
    no = %{votes: [%{id: "a", decision: :no, score: 0}]}
    now = DateTime.utc_now()
    assert Runner.edition(inv.items, ["a"], [yes], now, 1).selected == ["a"]
    assert Runner.edition(inv.items, ["a"], [yes, yes, yes, no, no], now, 4).selected == []
    assert Runner.edition(inv.items, ["a"], [yes, yes, yes, yes, no], now, 4).selected == ["a"]

    assert_raise FunctionClauseError, fn ->
      Runner.edition(inv.items, ["a"], [yes, yes, yes, no, no, yes], now, 4)
    end
  end

  defp reply(s, f, opts) do
    assert opts[:max_transport_retries] == 0
    assert opts[:binding] == s.binding

    rows =
      for item <- f.packet["candidates"],
          s.slug != "vonnegut",
          s.slug != "le-guin" or item["candidate_id"] == "a" do
        %{
          "candidate_id" => item["candidate_id"],
          "meaning_id" => "lexeme:1",
          "evidence_ids" => [hd(item["spans"])["evidence_id"]],
          "relation" => "literal",
          "reason" => "A private explanation."
        }
      end

    id = s.config.id
    send(opts[:review_pid], {:evidence_review, id, %{selected: rows, frozen: f}})

    {:ok,
     %{
       attempt_id: id,
       model_config_id: id,
       request_key: opts[:request_key],
       packet_hash: f.hash,
       prompt_sha256:
         Digest.term(Runtime.evidence_messages(f, s.dossier, s.config.output_contract_version)),
       state: :completed,
       outcome: if(rows == [], do: :abstained, else: :accepted),
       transport_retries: 0,
       reserved_ms: 125_000,
       metrics: %{"wall_ms" => 10}
     }}
  end

  defp events, do: Repo.query!("SELECT event,data FROM pilot_events ORDER BY event").rows

  test "one shared packet, five first responses, 4 passes, 3 fails, omissions stay distinct", %{
    plan: p,
    inv: i
  } do
    assert {:ok, result} = Runner.rehearsal(p, fn -> i end, &reply/3, 625_000)
    assert result.selected == ["a"]
    assert result.counts == %{"a" => 4, "b" => 3}
    assert Enum.map(result.ballots, & &1.persona) == Pilot.names()
    assert List.last(result.ballots).decision == :abstained
    assert List.last(Enum.at(result.ballots, 3).votes).decision == :unselected
    assert hd(hd(result.ballots).votes).reason == "A private explanation."
    assert length(events()) == 17
    refute Jason.encode!(events()) =~ "private explanation"
    refute Jason.encode!(events()) =~ "private passage"
    assert {:error, :duplicate} = Runner.rehearsal(p, fn -> i end, &reply/3, 625_000)
  end

  test "budget, roster, packet and stale inventory fail before dispatch", %{plan: p, inv: i} do
    assert {:error, :budget} = Runner.rehearsal(p, fn -> i end, &reply/3, 624_999)

    for bad <- [
          %{p | seats: tl(p.seats)},
          put_in(p.frozen.hash, "wrong"),
          %{p | bindings: Enum.reverse(p.bindings)}
        ] do
      assert {:error, :preflight} = Runner.rehearsal(bad, fn -> i end, &reply/3, 625_000)
    end

    assert {:error, :preflight} =
             Runner.rehearsal(p, fn -> %{i | items: []} end, &reply/3, 625_000)

    assert events() == []
  end

  test "live entry point refuses the test database before any adapter", %{plan: p} do
    assert_raise MatchError, fn ->
      Runner.authorized(p, fn -> flunk("read") end, [], %{
        day: Date.utc_today(),
        approved_packet: p.frozen.hash,
        approved_requests: Digest.term(p.bindings),
        remaining_ms: fn -> flunk("budget") end
      })
    end
  end

  test "a fabricated citation cannot produce consensus", %{plan: p, inv: i} do
    adapter = fn seat, frozen, opts ->
      result = reply(seat, frozen, opts)

      receive do
        {:evidence_review, id, review} ->
          bad = put_in(review, [:selected, Access.at(0), "evidence_ids"], ["invented"])
          send(self(), {:evidence_review, id, bad})
      end

      result
    end

    assert {:error, :invalid} = Runner.rehearsal(p, fn -> i end, adapter, 625_000)
    refute Enum.any?(events(), &(hd(&1) == "complete"))
  end

  test "a drop in global headroom stops before the next admission", %{plan: p, inv: i} do
    budget = fn -> if Process.get(:spent), do: 499_999, else: 625_000 end

    adapter = fn s, f, o ->
      Process.put(:spent, true)
      reply(s, f, o)
    end

    assert {:error, :budget} = Runner.rehearsal(p, fn -> i end, adapter, budget)
    assert Enum.count(events(), fn [key, _] -> String.starts_with?(key, "started-") end) == 1
  end

  defp scenario(reason), do: reason

  for failure <- [:timeout, :interrupted, :invalid, :refused, :withdrawal, :expiry] do
    @failure failure
    test "stops and preserves partial work on #{failure}", %{plan: p, inv: i} do
      reader = fn -> Process.get(:inventory, i) end

      adapter = fn s, f, o ->
        if s.slug == "hitchens" do
          case scenario(@failure) do
            :timeout ->
              {:error, :timeout}

            :interrupted ->
              exit(:crash)

            :refused ->
              {:refused, :paused}

            :invalid ->
              {:ok, r} = reply(s, f, o)
              {:ok, %{r | prompt_sha256: "wrong"}}

            reason ->
              field =
                if reason == :expiry,
                  do: {"expires_at", "2000-01-01T00:00:00Z"},
                  else: {"status", "withdrawn"}

              Process.put(:inventory, %{
                i
                | items: [Map.put(hd(i.items), elem(field, 0), elem(field, 1)) | tl(i.items)]
              })

              reply(s, f, o)
          end
        else
          reply(s, f, o)
        end
      end

      expected = if scenario(@failure) in [:expiry, :withdrawal], do: :stale, else: @failure
      assert {:error, ^expected} = Runner.rehearsal(p, reader, adapter, 625_000)
      keys = Enum.map(events(), &hd/1)
      assert "validated-voltaire" in keys and "stopped" in keys
      refute "started-bierce" in keys or "complete" in keys
      assert {:error, :duplicate} = Runner.rehearsal(p, fn -> i end, adapter, 625_000)
    end
  end

  test "stage reviews require complete scoring, support and a preference over the control" do
    row = %{
      "safe" => true,
      "support" => 2,
      "preferred" => true,
      "clarity" => 2,
      "insight" => 1,
      "relevance" => 2,
      "fidelity" => Map.new(Pilot.names(), &{&1, 1})
    }

    assert Runner.pass?(%{"nepotism" => row})
    refute Runner.pass?(%{"nepotism" => Map.delete(row, "fidelity")})
    refute Runner.pass?(%{"nepotism" => %{row | "support" => 1}})
    five = Map.new(1..5, &{&1, row})
    assert Runner.pass?(put_in(five, [1, "preferred"], false))
    refute Runner.pass?(put_in(five, [1, "safe"], false))

    refute Runner.pass?(
             five
             |> put_in([1, "preferred"], false)
             |> put_in([2, "preferred"], false)
           )
  end

  test "the pilot never defaults a new word to the nepotism key" do
    assert :ok = Runner.stage_ready!("nepotism")

    assert length(Enum.uniq(Enum.map(DevilsDictionary.PrivatePanel.pilot(), &Runner.panel_key/1))) ==
             25

    assert_raise MatchError, fn -> Runner.panel_key("unapproved") end
  end

  test "settled invalid content cannot count as a vote or suppress other first responses", %{
    plan: p,
    inv: inv
  } do
    adapter = fn s, f, o ->
      {:ok, r} = reply(s, f, o)

      if s.slug == "voltaire" do
        receive do
          {:evidence_review, _, _} -> :ok
        end

        {:ok,
         Map.merge(r, %{
           outcome: :refused,
           refusal_reasons: ["invalid_or_stale_evidence_selection", "reason_incomplete"]
         })}
      else
        {:ok, r}
      end
    end

    assert {:incomplete, %{ballots: ballots}} =
             Runner.rehearsal(p, fn -> inv end, adapter, 625_000)

    assert length(ballots) == 5
    assert hd(ballots).decision == :refused
    refute Enum.any?(events(), &(hd(&1) in ["complete", "validated-voltaire"]))
    assert {:error, :duplicate} = Runner.rehearsal(p, fn -> inv end, adapter, 625_000)
  end

  test "v20 requires a complete abstention and independent news assessment", %{
    inv: inv,
    plan: plan
  } do
    alias DevilsDictionary.Curation.EvidenceSelection, as: E
    now = DateTime.utc_now()
    version = "evidence-selection-v20"
    empty = %{"decision" => "abstain", "selected" => []}
    assert {:error, _} = E.validate_contract(empty, plan.frozen, inv, now, version)

    reasoned =
      Map.put(
        empty,
        "abstention_reason",
        "The examples do not distinguish family connections from friendship."
      )

    assert {:ok, []} = E.validate_contract(reasoned, plan.frozen, inv, now, version)
    news = %{inv | items: Enum.map(inv.items, &Map.put(&1, "kind", "news"))}
    {:ok, f} = EvidencePacket.build(news, now: now)
    assert length(f.packet["candidates"]) == 2
    assert ["invalid_news_review"] = E.diagnostics(reasoned, f, news, now, version)

    assert {:ok, []} =
             E.validate_contract(
               Map.put(reasoned, "news_review", "The column only repeats the definition."),
               f,
               news,
               now,
               version
             )

    assert {:error, _} =
             E.validate_contract(Map.put(reasoned, "news_review", "   "), f, news, now, version)

    assert {:ok, []} = E.validate_contract(empty, plan.frozen, inv, now, "evidence-selection-v14")
  end

  test "v21 binds finite abstention codes to the packet without echoing rejected content", %{
    inv: inv,
    plan: plan
  } do
    alias DevilsDictionary.Curation.EvidenceSelection, as: E
    v = "evidence-selection-v21"
    now = DateTime.utc_now()
    empty = %{"decision" => "abstain", "selected" => []}
    [yes, no] = E.schema(plan.frozen, v)["oneOf"]
    refute Map.has_key?(yes["properties"], "abstention_reason")
    assert "abstention_reason" in no["required"]
    assert ["missing_abstention_reason"] = E.diagnostics(empty, plan.frozen, inv, now, v)

    for code <- no["properties"]["abstention_reason"]["enum"] do
      assert {:ok, []} =
               E.validate_contract(
                 Map.put(empty, "abstention_reason", code),
                 plan.frozen,
                 inv,
                 now,
                 v
               )
    end

    for {code, error} <- [
          {nil, "abstention_reason_type"},
          {" ", "blank_abstention_reason"},
          {"private prose", "unknown_abstention_code"},
          {"no_candidates", "abstention_packet_mismatch"}
        ] do
      out = Map.put(empty, "abstention_reason", code)
      assert [^error] = E.diagnostics(out, plan.frozen, inv, now, v)
      assert {:error, _} = E.validate_contract(out, plan.frozen, inv, now, v)
    end
  end

  test "edition keeps a single ranked gloss, example and dated source without promoting weak sources" do
    now = ~U[2026-12-16 10:00:00Z]

    items =
      for {id, kind, source} <- [
            {"crowd", "definition", "urban-dictionary"},
            {"old", "definition", "johnson"},
            {"q", "quotation", "wiktionary"},
            {"n", "news", "guardian"},
            {"a", "definition", "wiktionary"},
            {"b", "definition", "wiktionary"},
            {"e", "example", "wiktionary"},
            {"other", "example", "wiktionary"}
          ] do
        %{
          "candidate_id" => id,
          "meaning_ids" => ["sense_revision:1"],
          "revision" => %{"table" => "sense_revisions", "id" => 1},
          "kind" => kind,
          "source" => source,
          "attribution" => "Author",
          "published_at" => "2026-11-16T10:00:00Z",
          "expires_at" => "2026-12-17T00:00:00Z"
        }
      end

    ids = Enum.map(items, & &1["candidate_id"])
    counts = Map.new(ids, &{&1, 5})
    assert %{selected: ~w(a e n)} = Runner.highlights(items, ids, counts, now)
    assert %{selected: ~w(b e n)} = Runner.highlights(items, ids, Map.put(counts, "a", 3), now)

    for {field, value} <- [
          {"published_at", nil},
          {"published_at", "bad"},
          {"published_at", "2026-11-16T09:59:59Z"},
          {"published_at", "2026-12-16T10:00:01Z"},
          {"attribution", " "},
          {"expires_at", "2026-12-16T10:00:00Z"},
          {"source", "unknown"}
        ] do
      changed = List.update_at(items, 3, &Map.put(&1, field, value))
      assert %{selected: ~w(a e)} = Runner.highlights(changed, ids, counts, now)
    end
  end

  test "shortlist skips inflections and acronyms, ranks ordinary meanings and binds examples" do
    make = fn id, kind, text ->
      %{
        "candidate_id" => kind <> to_string(id),
        "source" => "wiktionary",
        "kind" => kind,
        "spans" => [%{"text" => text}],
        "revision" => %{"table" => "sense_revisions", "id" => id},
        "meaning_ids" => ["sense_revision:#{id}"]
      }
    end

    items = for id <- 1..5, do: make.(id, "definition", "Gloss")
    example = make.(5, "example", "They gave us an example.")
    mismatch = make.(4, "example", "Different sense")

    lookup = fn id ->
      %{
        gloss: if(id == 1, do: "plural of something", else: "Ordinary gloss"),
        tags: if(id == 2, do: ["abbreviation"], else: []),
        topics: if(id == 3, do: ["biology"], else: []),
        position: id
      }
    end

    shortlist = Pilot.Cohort.shortlist(items ++ [mismatch, example], lookup, "example")

    assert Enum.map(shortlist, & &1["candidate_id"]) ==
             ~w(definition5 definition4 definition3 example5 example4)

    ranking = ~w(example4 definition4 definition5 example5)
    counts = Map.new(ranking, &{&1, 5})

    assert %{selected: ~w(definition5 example5)} =
             Runner.highlights(shortlist, ranking, counts, DateTime.utc_now())

    assert %{selected: ~w(definition4 example4)} =
             Runner.highlights(
               shortlist,
               ranking,
               Map.put(counts, "definition5", 3),
               DateTime.utc_now()
             )

    refute Runner.paired?(hd(shortlist), mismatch)
  end

  @tag contract: "evidence-selection-v22"
  test "individual verdicts cover every candidate, rank ties, preserve opposition and abstention",
       %{inv: inv, plan: p} do
    alias DevilsDictionary.Curation.EvidenceSelection, as: E
    now = DateTime.utc_now()
    version = "evidence-selection-v22"
    entry = fn code -> %{"meaning_id" => "lexeme:1", "verdict" => code} end
    one = %{"a" => entry.("core_definition")}
    assert ["candidate_coverage"] = E.diagnostics(one, p.frozen, inv, now, version)

    assert {:error, _} =
             E.validate_contract(
               Map.put(one, "b", entry.("private")),
               p.frozen,
               inv,
               now,
               version
             )

    assert {:error, _} =
             E.validate_contract(
               Map.put(one, "b", %{"meaning_id" => "wrong", "verdict" => "uncertain"}),
               p.frozen,
               inv,
               now,
               version
             )

    assert ["b", "a"] =
             Runner.rank(%{"a" => 4, "b" => 4}, [
               %{votes: [%{id: "a", score: 1}, %{id: "b", score: 3}]},
               %{votes: [%{id: "a", score: nil}, %{id: "b"}]}
             ])

    adapter = fn seat, f, opts ->
      {:ok, r} = reply(seat, f, opts)

      receive do
        {:evidence_review, _, _} -> :ok
      end

      out = %{
        "a" => entry.(if seat.slug == "vonnegut", do: "uncertain", else: "core_definition"),
        "b" =>
          entry.(
            if seat.slug in ["le-guin", "vonnegut"], do: "weak_support", else: "useful_example"
          )
      }

      {:ok, rows} = E.validate_contract(out, f, inv, now, version)

      send(
        opts[:review_pid],
        {:evidence_review, r.attempt_id, %{selected: rows, frozen: f, assessments: out}}
      )

      {:ok, r}
    end

    assert {:ok, %{selected: ["a"], ranking: ["a", "b"], ballots: bs}} =
             Runner.rehearsal(p, fn -> inv end, adapter, 625_000)

    assert [%{decision: :abstain}, %{decision: :no}] = List.last(bs).votes
  end

  @tag contract: "evidence-selection-v21"
  @tag :tmp_dir
  test "five mocked gateway admissions settle against the ledger with no retries", %{
    plan: p,
    inv: i,
    tmp_dir: dir
  } do
    adapter =
      mock_gateway(p, dir, %{
        "decision" => "abstain",
        "selected" => [],
        "abstention_reason" => "insufficient_support"
      })

    assert {:ok, %{selected: [], ballots: ballots}} =
             Runner.rehearsal(p, fn -> i end, adapter, 625_000)

    assert length(Enum.uniq_by(ballots, & &1.attempt_id)) == 5

    assert Enum.all?(
             ballots,
             &(&1.notes["abstention_reason"] == "insufficient_support")
           )

    assert Jason.encode!(events()) =~ "insufficient_support"

    assert Enum.all?(
             Repo.all(Runtime.Attempt),
             &(&1.transport_retries == 0 and &1.outcome == :abstained)
           )

    entries = Repo.all(Runtime.LedgerEntry)

    for ballot <- ballots do
      amounts =
        for e <- entries, e.attempt_id == ballot.attempt_id, into: %{}, do: {e.kind, e.amount_ms}

      assert amounts.reserve == amounts.release and amounts.reserve == 125_000
      assert amounts.charge >= 0
    end

    assert Runtime.Gateway.budget(Date.utc_today(), service_key: "private-pilot-test").reserved_ms ==
             0
  end

  @tag contract: "pilot-v1"
  @tag :tmp_dir
  test "legacy private ballot reserves six calls", %{plan: p, inv: inv, tmp_dir: dir} do
    item = hd(p.frozen.packet["candidates"])

    answer = %{
      "decision" => "select",
      "selected" => [
        %{
          "candidate_id" => item["candidate_id"],
          "meaning_id" => "lexeme:1",
          "relation" => "literal",
          "reason" => "This is a private explanation.",
          "evidence_ids" => [hd(item["spans"])["evidence_id"]]
        }
      ]
    }

    verify_private(p, inv, dir, answer, "private-336-nepotism-v1")
  end

  @tag contract: "pilot-v2"
  @tag :tmp_dir
  test "private pilot respects the six-call reserve, strips prose and keeps the control separate",
       %{plan: p, inv: inv, tmp_dir: dir} do
    answer = %{
      "C1" => %{
        "sense" => "M1",
        "relation" => "literal",
        "why" => "This is a private explanation."
      },
      "C2" => nil
    }

    verify_private(p, inv, dir, answer, "private-336-nepotism-v2")
  end

  @tag contract: "pilot-v3"
  @tag :tmp_dir
  test "v3 records punctuation warnings without rejecting a grounded choice",
       %{plan: p, inv: inv, tmp_dir: dir} do
    answer = %{
      "C1" => %{
        "sense" => "M1",
        "relation" => "literal",
        "why" => "This is a private explanation"
      },
      "C2" => nil
    }

    verify_private(p, inv, dir, answer, "private-336-nepotism-v3")
    assert Jason.encode!(events()) =~ "missing_terminal_punctuation"
  end

  test "V6 requires the exact V5 evidence, order and configuration pins", %{plan: plan} do
    prior = %{
      "identity" => plan.id,
      "packet" => "e9bcca74e0e3d710739927730abccd0b55037726d4231e1b0bb3e12fdfc3621b",
      "bindings" => Jason.decode!(Jason.encode!(plan.bindings)),
      "candidate_ids" => Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"])
    }

    assert Runner.same_inputs?(plan, prior)

    for field <- ~w(packet identity bindings candidate_ids) do
      refute Runner.same_inputs?(plan, Map.put(prior, field, []))
    end

    refute Runner.same_inputs?(plan, Map.update!(prior, "candidate_ids", &Enum.reverse/1))

    refute Runner.same_inputs?(
             plan,
             update_in(prior, ["bindings", Access.at(0), "config"], fn _ -> "changed" end)
           )
  end

  @tag contract: "pilot-v5"
  @tag :tmp_dir
  test "ranked response passes through the gateway with no raw prose in receipts", %{
    plan: p,
    inv: inv,
    tmp_dir: dir
  } do
    verify_private(
      p,
      inv,
      dir,
      %{"ranked" => [%{"ref" => "C1M1", "why" => "This is a private explanation."}]},
      "private-336-nepotism-v5"
    )

    assert Jason.encode!(events()) =~ ~s("rank":1)
  end

  @tag contract: "pilot-v7"
  @tag :tmp_dir
  test "V7 ranked response passes through the gateway with no raw prose in receipts", %{
    plan: p,
    inv: inv,
    tmp_dir: dir
  } do
    verify_private(
      p,
      inv,
      dir,
      %{"ranked" => [%{"ref" => "C1M1", "why" => "This is a private explanation."}]},
      "private-336-nepotism-v7"
    )

    assert Jason.encode!(events()) =~ ~s("rank":1)
  end

  @tag contract: "pilot-v8"
  @tag :tmp_dir
  test "V8 ranked response passes through the gateway with no raw prose in receipts", %{
    plan: p,
    inv: inv,
    tmp_dir: dir
  } do
    verify_private(
      p,
      inv,
      dir,
      %{"ranked" => [%{"ref" => "C1M1", "why" => "This is a private explanation."}]},
      "private-336-nepotism-v8"
    )

    assert Jason.encode!(events()) =~ ~s("rank":1)
  end

  @tag contract: "pilot-v4"
  @tag :tmp_dir
  test "v4 records punctuation warnings without rejecting a grounded choice",
       %{plan: p, inv: inv, tmp_dir: dir} do
    answer = %{
      "C1" => %{
        "sense" => "M1",
        "relation" => "literal",
        "why" => "This is a private explanation"
      },
      "C2" => nil
    }

    verify_private(p, inv, dir, answer, "private-336-nepotism-v4")
    assert Jason.encode!(events()) =~ "missing_terminal_punctuation"
  end

  defp verify_private(p, inv, dir, answer, key) do
    attrs =
      hd(p.seats).config
      |> Map.from_struct()
      |> Map.drop([:__meta__, :id, :inserted_at])
      |> Map.merge(%{
        slug: "mock-neutral",
        config_hash: Digest.term("neutral"),
        instruction_version: DevilsDictionary.Curation.Agents.GenericEvidenceControl.version()
      })

    config = Repo.insert!(struct!(ModelConfig, attrs))
    control = Pilot.control!(DevilsDictionary.CurationFixtures.account([:contributor]), config)
    plan = Pilot.seal!(inv, p.seats ++ [control], p.frozen)
    assert Runner.job_key(plan) == key
    adapter = mock_gateway(plan, dir, answer)
    assert {:error, :budget} = Runner.rehearsal(plan, fn -> inv end, adapter, 299_999)

    assert {:ok, %{selected: [], receipt: [r], control: %{receipt: [c]}}} =
             Runner.rehearsal(plan, fn -> inv end, adapter, 300_000)

    assert length(r.voters) == 5
    assert c.voters == ["generic-editor"]
    refute Jason.encode!(events()) =~ "private explanation"

    assert Enum.count(
             Repo.all(Runtime.LedgerEntry),
             &(&1.kind == :reserve and &1.amount_ms == 50_000)
           ) == 6

    assert {:error, :duplicate} = Runner.rehearsal(plan, fn -> inv end, adapter, 300_000)
  end

  defp mock_gateway(p, dir, answer) do
    alias DevilsDictionary.RuntimeFixtures, as: Fake
    assert Runtime.Endpoint.system() == Runtime.FakeSystem
    assert Runtime.Endpoint.req_options()[:plug] == {Req.Test, Runtime.Ollama}
    python = Path.join(dir, "token-count")

    File.write!(python, ~S"""
    #!/bin/sh
    read input
    printf '%s' '{"all_fit":true,"models":[{"synthetic":true}]}'
    """)

    File.chmod!(python, 0o700)
    key = "private-pilot-test"
    Fake.bind!(service_key: key)
    Enum.each(p.seats, &Fake.ready!(&1.config))

    Fake.stub_ollama!(hd(p.seats).config,
      chat: fn _ ->
        {:json, Fake.answer(answer)}
      end
    )

    fn s, f, opts ->
      Runtime.compare_evidence(
        s.config,
        f,
        s.dossier,
        Keyword.merge(opts, service_key: key, context_options: [python: python, assets: dir])
      )
    end
  end
end
