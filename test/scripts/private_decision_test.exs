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

  test "V5 ranks break ties without allowing minority picks through", c do
    ballots =
      for {name, i} <- Enum.with_index(PrivatePilot.names()) do
        ids = if i < 3, do: ~w(c3 c2 c1 c0), else: ~w(c2 c1 c0)

        %{
          persona: name,
          votes:
            for(
              {id, pos} <- Enum.with_index(ids, 1),
              do: %{id: id, rank: pos, decision: :yes, meaning: "m"}
            )
        }
      end

    r = Decision.edition(ballots, c.f, c.now, 4)
    assert r.selected == ~w(c2 c1 c0)
    assert List.last(r.receipt).status == :proposed
  end

  test "V5 validates ordered refs, abstention and unsupported quotes", c do
    pick = %{"ref" => "C2M1", "why" => "A specific reader benefit."}

    check = fn rows ->
      DevilsDictionary.Curation.EvidenceSelection.validate_contract(
        %{"ranked" => rows},
        c.f,
        c.inv,
        c.now,
        "pilot-v5"
      )
    end

    assert {:ok, []} = check.([])
    assert {:ok, [a, b]} = check.([pick, %{pick | "ref" => "C1M1"}])

    assert [a["candidate_id"], b["candidate_id"]] ==
             Enum.map(Enum.take(c.f.packet["candidates"], 2), & &1["candidate_id"])
             |> Enum.reverse()

    for bad <- [
          [pick, pick],
          [%{pick | "ref" => "C0M1"}],
          [%{pick | "why" => "This “fabrication” is wrong."}],
          List.duplicate(pick, 5)
        ] do
      assert {:error, _} = check.(bad)
    end
  end

  test "V5 excludes disputed passages, dates analogies and requires attributed news" do
    alias DevilsDictionary.Curation.RankedBallot

    disputed = %{
      "kind" => "quotation",
      "spans" => [%{"text" => "An official is accused of favoritism."}],
      "meaning_ids" => ["m"]
    }

    refute RankedBallot.supported?(disputed, "The official grants favors.")

    assert RankedBallot.schema(%{"candidates" => [disputed]})["properties"]["ranked"]["maxItems"] ==
             0

    analogy = %{disputed | "spans" => [%{"text" => "The 1989 article calls it brand nepotism."}]}
    refute RankedBallot.supported?(analogy, "A contemporary analogy in business.")
    refute RankedBallot.supported?(analogy, "A 1980 analogy in business.")
    assert RankedBallot.supported?(analogy, "A 1989 retail analogy.")
    news = %{"kind" => "news", "spans" => [%{"text" => "Younger adults expressed concern."}]}
    assert RankedBallot.supported?(news, "The Guardian describes younger readers’ concerns.")

    for why <- [
          "It describes younger readers’ concerns.",
          "Guardian proves misconduct despite concerns.",
          "The Guardian reports 90% are concerned.",
          "Guardian reports corruption concerns."
        ] do
      refute RankedBallot.supported?(news, why)
    end
  end

  test "rank failures identify rules without storing submitted reasons or identifiers", c do
    first = %{"ref" => "C1M1", "why" => "A specific reader benefit."}

    answer = %{
      "ranked" => [
        first,
        first,
        %{"ref" => "private", "why" => "A private detail."},
        %{"ref" => "C2M1", "why" => "A claim about corruption."}
      ]
    }

    assert DevilsDictionary.Curation.EvidenceSelection.diagnostics(
             answer,
             c.f,
             c.inv,
             c.now,
             "pilot-v5"
           ) == [
             "rank_2_duplicate_candidate",
             "rank_3_unknown_or_excluded_ref",
             "rank_4_disputed_claim"
           ]

    assert {:error, _} =
             DevilsDictionary.Curation.EvidenceSelection.validate_contract(
               answer,
               c.f,
               c.inv,
               c.now,
               "pilot-v5"
             )
  end

  test "V7 binds source and relation without requiring repeated labels" do
    alias DevilsDictionary.Curation.RankedBallot

    news = %{
      "kind" => "news",
      "source" => "guardian",
      "attribution" => "Author · The Guardian",
      "published_at" => "2026-11-19",
      "spans" => [%{"text" => "Younger adults expressed concern."}]
    }

    why = "Shows how attitudes differ across generations."
    refute RankedBallot.supported?(news, why, "pilot-v5")
    assert RankedBallot.supported?(news, why, "pilot-v7")
    assert RankedBallot.supported?(news, why, "pilot-v8")

    for bad <- [
          "Shows nepotism as a daily reality for young people.",
          "Reports concerns about everyday nepotism.",
          "Young people suffer nepotism.",
          "Reports widespread favoritism as a concern."
        ] do
      refute RankedBallot.supported?(news, bad, "pilot-v8")
    end

    refute RankedBallot.supported?(Map.delete(news, "attribution"), why, "pilot-v7")

    for bad <- [
          "BBC reports public concern.",
          "It proves nepotism is rising.",
          "Concern is at 99%.",
          "The official committed fraud.",
          "Older adults are more concerned."
        ] do
      refute RankedBallot.supported?(news, bad, "pilot-v7")
    end

    item = %{
      "kind" => "quotation",
      "spans" => [%{"text" => "Retailers call this brand nepotism."}]
    }

    assert RankedBallot.supported?(item, "Shows how favoritism extends to retail.", "pilot-v7")
    assert RankedBallot.relation(item) == "editorial_analogy"
    refute RankedBallot.supported?(item, "A literal case of family hiring.", "pilot-v7")
    refute RankedBallot.supported?(item, "A contemporary case of favoritism.", "pilot-v7")
  end

  test "V8 only links the reviewed revisions without merging votes" do
    alias DevilsDictionary.PrivatePilot.Decision

    items =
      Map.new(
        [
          {"sense-107725", "wordnet", "sense_revision:107725",
           "0bdbf3d56e149190c801ded9823a2f1b7cda38b43596eae32a832e353114fa38"},
          {"sense-250258", "wiktionary", "sense_revision:250258",
           "5dc6eaae251510203117964d62076b8825bef2fae156d4fcf99c246588eeb435"},
          {"example-250258-0", "wiktionary", "sense_revision:250258",
           "468cc9278728539f17fc20732bb1a50c238a03d683df0d8c7c896e65d5d06cf9"}
        ],
        fn {id, source, meaning, hash} ->
          {id,
           %{"source" => source, "meaning_ids" => [meaning], "spans" => [%{"sha256" => hash}]}}
        end
      )

    a = %{id: "sense-107725", meaning: "sense_revision:107725"}
    b = %{id: "example-250258-0", kind: "example", meaning: "sense_revision:250258"}
    assert Decision.reviewed_match?("pilot-v8", "nepotism", a, b, items)
    refute Decision.reviewed_match?("pilot-v7", "nepotism", a, b, items)
    refute Decision.reviewed_match?("pilot-v8", "nepotism", a, %{b | kind: "quotation"}, items)

    for id <- Map.keys(items) do
      refute Decision.reviewed_match?(
               "pilot-v8",
               "nepotism",
               a,
               b,
               put_in(items, [id, "spans"], [%{"sha256" => "changed"}])
             )
    end
  end

  test "cohort news explains usage without asserting misconduct or carrying over nepotism guidance" do
    alias DevilsDictionary.Curation.RankedBallot

    news = %{
      "kind" => "news",
      "source" => "guardian",
      "meaning_ids" => ["pilot_word:corruption"],
      "attribution" => "Author · The Guardian",
      "published_at" => "2026-12-19",
      "spans" => [%{"text" => "A film about corruption."}]
    }

    assert RankedBallot.supported?(news, "Illustrates corruption as a theme in film.", "pilot-v8")
    refute RankedBallot.supported?(news, "Illustrates the mayor's corruption.", "pilot-v8")
    refute RankedBallot.supported?(news, "Proves corruption in the city.", "pilot-v8")
    packet = %{"target" => %{"word" => "corruption"}, "candidates" => [news]}

    [system, _] =
      RankedBallot.guide([%{content: ""}, %{content: Jason.encode!(packet)}], "pilot-v8")

    refute system.content =~ "age groups"
    assert system.content =~ "language of the passage"
  end
end
