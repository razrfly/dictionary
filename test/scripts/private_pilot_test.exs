for f <- ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner),
    do: Code.require_file("../../scripts/#{f}.ex", __DIR__)

defmodule DevilsDictionary.PrivatePilotTest do
  use DevilsDictionary.DataCase, async: false
  alias DevilsDictionary.PrivatePilot, as: Pilot
  alias Pilot.Runner
  alias DevilsDictionary.Curation.{Digest, Evidence, Runtime, Agents.PanelDossiers}
  alias Runtime.{ModelConfig, EvidencePacket}

  setup do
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
              output_contract_version: "evidence-selection-v14",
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

  @tag :tmp_dir
  test "five mocked gateway admissions settle against the ledger with no retries", %{
    plan: p,
    inv: i,
    tmp_dir: dir
  } do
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
        {:json, Fake.answer(%{"decision" => "abstain", "selected" => []})}
      end
    )

    adapter = fn s, f, opts ->
      Runtime.compare_evidence(
        s.config,
        f,
        s.dossier,
        Keyword.merge(opts, service_key: key, context_options: [python: python, assets: dir])
      )
    end

    assert {:ok, %{selected: [], ballots: ballots}} =
             Runner.rehearsal(p, fn -> i end, adapter, 625_000)

    assert length(Enum.uniq_by(ballots, & &1.attempt_id)) == 5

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

    assert Runtime.Gateway.budget(Date.utc_today(), service_key: key).reserved_ms == 0
  end
end
