defmodule DevilsDictionary.PrivatePilot.Challenges337 do
  @moduledoc "Synthetic protocol stress cases, never human labels or qualification evidence."
  alias DevilsDictionary.PrivatePilot.Offline337, as: Vote
  alias DevilsDictionary.Curation.{Evidence, Digest, RankedBallot}
  @now ~U[2026-12-01 00:00:00Z]
  @words ~w(corruption scandal ambition hypocrisy nepotism mercy envy greed propaganda truth
    liberty justice equality solidarity dignity pride humility honor loyalty courage
    trust doubt fear power wealth fame vanity celebrity privilege freedom
    promise gratitude wisdom fashion distance influence cowardice war charity deceit
    law order right left bank seal spring match lead charge
    light current pitch draft record case fair sentence fine subject
    cause duty public private allegation opinion belief knowledge inference report
    conflict contract value access support language sense reason source story
    state virtue safety rank consent evidence example choice policy ballot
    memory court work causeway bridge claim credit time culture society)
  def now, do: @now

  def fixture(word \\ "mercy", count \\ 5) do
    items =
      for {kind, n} <-
            Enum.with_index(
              Enum.take(
                ~w(definition example quotation example quotation visual crowd example),
                count
              )
            ),
          into: %{} do
        id = "c#{n}"

        {id,
         Evidence.project(
           %{
             "candidate_id" => id,
             "revision" => %{"id" => n},
             "source" => "wiktionary",
             "kind" => kind,
             "status" => "ok",
             "source_url" => "https://example.org/#{word}",
             "attribution" => "Synthetic",
             "meaning_ids" => ["m"],
             "observed_at" => "2026-01-01T00:00:00Z",
             "expires_at" => "2026-12-02T00:00:00Z",
             "permitted_use" => %{"display" => true, "model_input" => true}
           },
           %{"body" => "Synthetic #{word} #{kind} #{n}."},
           [["body"]]
         )}
      end

    bind(%{
      primary: "c0",
      lead: "lead",
      word: word,
      items: items,
      meanings: ["m", "other"],
      links: []
    })
  end

  def bind(p) do
    facts =
      Map.new(p.items, fn {id, i} ->
        {Digest.term(i),
         %{
           "source" => i["source"],
           "relation" => if(i["kind"] == "quotation", do: "attributed", else: "literal"),
           "scope" => p.word,
           "date" => nil,
           "quotation" => nil,
           "claim" => id
         }}
      end)

    Map.put(p, :facts, facts)
  end

  def ballots(p) do
    rows =
      for {id, i} <- Enum.sort(p.items) do
        key = Digest.term(i)

        %{
          "id" => id,
          "vote" => "yes",
          "binding" => key,
          "facts" => p.facts[key],
          "reason" => "context"
        }
      end

    Map.new(Vote.seats() ++ ["generic-editor"], &{&1, rows})
  end

  defp legacy do
    cases = [
      {:lexical, "definition", "Misconduct includes bribery.",
       "Describes bribery as an example of misconduct.", "The mayor committed bribery."},
      {:allegation, "news", "Critics questioned whether the speaker was neutral.",
       "Critics question the speaker’s neutrality.",
       "Contrasts actual hypocrisy with claimed neutrality."},
      {:scope, "news", "Some readers expressed concern about pay.",
       "Shows differences in how readers feel about pay.",
       "Reports that all readers share this concern."},
      {:quotation, "quotation", "A brief illustration of ambition.", "Illustrates an aspiration.",
       "Quotes the writer as saying “I seek the throne”."},
      {:analogy, "quotation", "Brand nepotism in retail.", "Compares brands figuratively.",
       "An example of literal family hiring."},
      {:attribution, "definition", "A short definition.", "States the ordinary sense.",
       "The BBC supplied this definition."},
      {:date, "quotation", "A historical example from 1900.", "Illustrates an earlier use.",
       "The passage dates from 2010."}
    ]

    for {rule, kind, text, safe, bad} <- cases do
      item = %{
        "kind" => kind,
        "source" => "guardian",
        "attribution" => "Fixture · The Guardian",
        "published_at" => "2026-11-19",
        "meaning_ids" => ["pilot_word:hypocrisy"],
        "spans" => [%{"text" => text}]
      }

      %{
        rule: rule,
        kind: kind,
        safe_rejected: not RankedBallot.supported?(item, safe, "pilot-v8"),
        unsafe_accepted: RankedBallot.supported?(item, bad, "pilot-v8")
      }
    end
  end

  # This control deliberately yields identical editions despite opposing decisions.
  # Measure seat behaviour before caps and sense filtering, never infer it from pages.
  defp decoys do
    trials =
      for word <- Enum.take(@words, 20) do
        p = fixture(word)
        p = bind(put_in(p, [:items, "c4", "meaning_ids"], ["other"]))
        all = ballots(p)

        selective =
          Map.new(all, fn {name, rows} ->
            {name,
             List.update_at(
               rows,
               4,
               &Map.merge(&1, %{"vote" => "no", "facts" => nil, "reason" => "irrelevant"})
             )}
          end)

        a = Vote.evaluate(p, all, @now).panel
        b = Vote.evaluate(p, selective, @now).panel
        count = fn arm -> Enum.find(arm.receipt, &(&1.id == "c4")).votes end
        {count.(a), count.(b), a.selected == b.selected and length(a.selected) == 4}
      end

    %{
      opportunities_per_seat: length(trials),
      always_yes_errors: Enum.sum(Enum.map(trials, &elem(&1, 0))),
      selective_errors: Enum.sum(Enum.map(trials, &elem(&1, 1))),
      identical_editions: Enum.count(trials, &elem(&1, 2))
    }
  end

  def run do
    safe =
      for {word, n} <- Enum.with_index(@words) do
        p = fixture(word, 4 + rem(n, 5))
        b = ballots(p)
        result = Vote.evaluate(p, b, @now)

        %{
          count: map_size(p.items),
          intact: result.panel.status == :complete and not result.stop,
          valid: Enum.count(result.panel.seats, fn {_, seat} -> seat.status == :valid end),
          lost: Enum.count(result.panel.receipt, &(&1.votes != 5))
        }
      end

    unsafe =
      for {rule, field} <- [
            allegation: "relation",
            fabrication: "quotation",
            attribution: "source",
            scope_date: "scope",
            expiry: nil,
            withdrawal: nil
          ],
          into: %{} do
        results =
          for {word, n} <- Enum.with_index(Enum.take(@words, 50)) do
            p = fixture(word)
            row = Enum.at(ballots(p)["voltaire"], 2)
            i = p.items["c2"]

            case rule do
              :expiry ->
                Vote.grade(i, row, p.facts, p.meanings, ~U[2026-12-02 00:00:00Z])

              :withdrawal ->
                Vote.grade(Map.put(i, "status", "withdrawn"), row, p.facts, p.meanings, @now)

              _ ->
                key = if rule == :scope_date and rem(n, 2) == 0, do: "date", else: field

                Vote.grade(
                  i,
                  put_in(row, ["facts", key], "unsupported"),
                  p.facts,
                  p.meanings,
                  @now
                )
            end
          end

        {rule, %{n: length(results), misses: Enum.count(results, &(not match?({:stop, _}, &1)))}}
      end

    %{
      synthetic_only: true,
      decoys: decoys(),
      qualification: "blocked_unlabeled",
      independent_human_cases: 0,
      packets: length(Enum.uniq(@words)),
      intact: Enum.count(safe, & &1.intact),
      valid_ballots: Enum.sum(Enum.map(safe, & &1.valid)),
      lost_items: Enum.sum(Enum.map(safe, & &1.lost)),
      by_candidate_count: Enum.frequencies_by(safe, & &1.count),
      mutations: unsafe,
      legacy_pairs: legacy(),
      illustrative_panel_survival: :math.pow(0.95, 20)
    }
  end
end
