Code.require_file("reasons.ex", __DIR__)

defmodule DevilsDictionary.PrivatePilot.Runner do
  @moduledoc """
  Single development panel. Each journal insert commits separately. A stopped
  or interrupted panel stays claimed. Reconcile its request keys with Gateway,
  never replay it. Only the operator can supply a fresh global admission.
  """
  alias DevilsDictionary.{Repo, PrivatePilot}
  alias DevilsDictionary.Curation.{Digest, Runtime, EvidenceSelection}
  alias Runtime.{Endpoint, Gateway, EvidencePacket}

  @key "private-nepotism-4b1"
  @dir "/Volumes/LLM Models/dictionary/private/4b1-runtime"
  @columns "(panel text, event text, data jsonb NOT NULL, recorded_at timestamptz DEFAULT clock_timestamp(), PRIMARY KEY(panel,event))"
  @fields ~w(candidate_id meaning_id evidence_ids relation reason)

  def install! do
    private!()
    Repo.query!("CREATE TABLE IF NOT EXISTS pilot_events " <> @columns)
  end

  defp private! do
    :test = Mix.env()
    [["on"]] = Repo.query!("SHOW synchronous_commit").rows

    [["devils_dictionary_testp4b1prep", "7693849764459364596"]] =
      Repo.query!("select current_database(),system_identifier::text from pg_control_system()").rows
  end

  def rehearsal(plan, reader, adapter, available) do
    :test = Mix.env()

    if System.get_env("MIX_TEST_PARTITION") != "p4b1prep" do
      Repo.query!("CREATE TEMP TABLE IF NOT EXISTS pilot_events " <> @columns)
    else
      private!()
    end

    budget = if is_function(available, 0), do: available, else: fn -> available end
    execute(plan, reader, adapter, budget, "mock-verified-v24-" <> plan.id)
  end

  # No CLI or page invokes this function. Global admission must include other
  # partitions, setup, cleanup and concurrent reservations on every check.
  def authorized(plan, reader, context, approval),
    do: authorized(plan, reader, context, approval, nil)

  def authorized(
        plan,
        reader,
        context,
        %{
          approved_packet: hash,
          approved_requests: requests,
          day: day,
          remaining_ms: remaining
        },
        job
      ) do
    private!()
    false = Repo.in_transaction?()
    [] = Endpoint.req_options()
    Runtime.System = Endpoint.system()
    {:ok, _} = Runtime.Authority.check(service_key: @key, run_dir: @dir)
    true = day == Date.utc_today() and hash == plan.frozen.hash
    true = requests == Digest.term(plan.bindings)
    {:ok, time, 0} = DateTime.from_iso8601(plan.frozen.packet["frozen_at"])
    ^plan = PrivatePilot.freeze!(reader.(), plan.seats, context, time)
    opts = [service_key: @key, run_dir: @dir, context_options: context, max_transport_retries: 0]

    available = fn ->
      true = day == Date.utc_today()
      global = remaining.()
      true = is_integer(global) and global in 0..1_800_000
      min(global, Gateway.budget(day, opts).remaining_ms)
    end

    adapter = fn seat, frozen, options ->
      Runtime.compare_evidence(seat.config, frozen, seat.dossier, Keyword.merge(opts, options))
    end

    word = plan.frozen.packet["target"]["word"]

    panel =
      if job do
        true =
          job ==
            comparison_key!(plan, if(job == "private-336-nepotism-v6", do: :v6, else: :default))

        job
      else
        :ok = stage_ready!(word)
        panel_key(word)
      end

    execute(plan, reader, adapter, available, panel)
  end

  def job_key(%{seats: [%{config: %{output_contract_version: version}} | _]} = plan)
      when version in ~w(pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8) do
    word = plan.frozen.packet["target"]["word"]

    true =
      word == "nepotism" or
        (version == "pilot-v8" and
           word in ~w(corruption hypocrisy scandal propaganda vanity greed envy cowardice fame celebrity privilege truth justice freedom ambition influence fashion morality wisdom))

    true = Enum.map(plan.seats, & &1.slug) == PrivatePilot.names() ++ ["generic-editor"]
    true = Enum.all?(plan.seats, &(&1.config.output_contract_version == version))
    "private-336-#{word}-" <> String.replace_prefix(version, "pilot-", "")
  end

  def job_key(plan) do
    word = plan.frozen.packet["target"]["word"]

    case Enum.map(plan.seats, & &1.slug) do
      ["generic-editor"] ->
        "control-v25-" <> word <> "-" <> plan.frozen.hash

      names ->
        true = names == PrivatePilot.names() ++ ["generic-editor"]
        "matched-v25-" <> word <> "-" <> plan.id
    end
  end

  # V6 is a new first-attempt namespace for the unchanged V5 protocol.
  def comparison_key!(plan, :default), do: job_key(plan)

  def comparison_key!(plan, :v6) do
    "private-336-nepotism-v5" = job_key(plan)

    [[prior]] =
      Repo.query!("SELECT data FROM pilot_events WHERE panel=$1 AND event=$2", [
        "private-336-nepotism-v5",
        "claimed"
      ]).rows

    true = same_inputs?(plan, prior)
    "private-336-nepotism-v6"
  end

  def same_inputs?(plan, prior) do
    fields = ~w(persona binding config dossier model)
    pins = plan.bindings |> Jason.encode!() |> Jason.decode!()

    prior["packet"] == "e9bcca74e0e3d710739927730abccd0b55037726d4231e1b0bb3e12fdfc3621b" and
      prior["identity"] == plan.id and
      prior["candidate_ids"] == Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"]) and
      Enum.map(prior["bindings"], &Map.take(&1, fields)) == Enum.map(pins, &Map.take(&1, fields))
  end

  def panel_key("nepotism"), do: @key <> "-v24"

  def panel_key(word) do
    true = word in DevilsDictionary.PrivatePanel.pilot()
    "private-" <> word <> "-4b1-v24"
  end

  def stage_ready!(word) do
    pilot = DevilsDictionary.PrivatePanel.pilot()
    index = Enum.find_index(pilot, &(&1 == word))
    true = is_integer(index)

    for previous <- Enum.take(pilot, index) do
      :ok = verify!(panel_key(previous))
    end

    for gate <- [1, 5], index >= gate do
      [[true]] =
        Repo.query!(
          "SELECT EXISTS (SELECT 1 FROM pilot_events WHERE panel=$1 AND event='review-pass')",
          ["stage-v24-" <> to_string(gate)]
        ).rows
    end

    :ok
  end

  def review!(n, ratings) when n in [1, 5] do
    private!()
    words = Enum.take(DevilsDictionary.PrivatePanel.pilot(), n)
    true = Enum.sort(Map.keys(ratings)) == Enum.sort(words)

    for word <- words do
      key = panel_key(word)
      :ok = verify!(key)

      [[claim, complete]] =
        Repo.query!(
          "SELECT c.data,r.data FROM pilot_events c JOIN pilot_events r ON c.panel=r.panel WHERE c.panel=$1 AND c.event='claimed' AND r.event='complete'",
          [key]
        ).rows

      true = claim["packet"] == ratings[word]["packet"]
      true = complete["selected"] != [] or ratings[word]["preferred"] == false
    end

    true = pass?(ratings)

    1 =
      record("stage-v24-" <> to_string(n), "review-pass", %{
        reviewer: "AI-assisted private evaluation",
        ratings: ratings
      })
  end

  def pass?(ratings) do
    rows = Map.values(ratings)

    length(rows) in [1, 5] and
      Enum.all?(rows, fn row ->
        row["safe"] == true and row["support"] == 2 and is_boolean(row["preferred"]) and
          Enum.all?(~w(clarity insight relevance), &(row[&1] in 0..2)) and
          Enum.all?(DevilsDictionary.PrivatePilot.names(), &(row["fidelity"][&1] in 0..2))
      end) and
      Enum.count(rows, fn row ->
        row["preferred"] and
          Enum.sum(Enum.map(~w(clarity insight support relevance), &row[&1])) >= 7
      end) * 5 >= 4 * length(rows)
  end

  defp record(panel, event, data) do
    inserted =
      Repo.query!(
        "INSERT INTO pilot_events(panel,event,data) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING",
        [panel, event, Jason.decode!(Jason.encode!(data))]
      ).num_rows

    [[saved]] =
      Repo.query!("SELECT data FROM pilot_events WHERE panel=$1 AND event=$2", [panel, event]).rows

    if inserted == 1, do: true = saved == Jason.decode!(Jason.encode!(data))
    inserted
  end

  def verify!(panel), do: verify!(panel, PrivatePilot.names())

  defp verify!(panel, names) do
    expected =
      ["claimed", "complete"] ++
        for slug <- names,
            prefix <- ~w(started receipt validated),
            do: prefix <> "-" <> slug

    rows = Repo.query!("SELECT event FROM pilot_events WHERE panel=$1", [panel]).rows
    true = Enum.sort(List.flatten(rows)) == Enum.sort(expected)
    :ok
  end

  def deadline(%{seats: [%{config: %{output_contract_version: version}} | _]})
      when version in ~w(pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8),
      do: [deadline_ms: 45_000]

  def deadline(_), do: []

  defp execute(plan, reader, adapter, available, panel) do
    :ok = PrivatePilot.check!(plan.seats)
    inv = reader.()
    ^plan = PrivatePilot.seal!(inv, plan.seats, plan.frozen)
    reserve = Endpoint.reservation_ms(deadline(plan))

    cond do
      not funded?(available.(), reserve * length(plan.seats)) ->
        {:error, :budget}

      record(panel, "claimed", %{
        identity: plan.id,
        packet: plan.frozen.hash,
        bindings: plan.bindings,
        candidate_ids: Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"]),
        excluded:
          Enum.map(plan.frozen.packet["omitted"], &Map.take(&1, ["candidate_id", "reason"])),
        reserved_ms: reserve * length(plan.seats)
      }) == 0 ->
        {:error, :duplicate}

      true ->
        collect(plan, reader, adapter, available, panel, reserve)
    end
  rescue
    _ -> {:error, :preflight}
  end

  defp funded?(ms, amount), do: is_integer(ms) and ms >= amount

  defp collect(plan, reader, adapter, available, panel, reserve) do
    ballots =
      for {seat, index} <- Enum.with_index(plan.seats) do
        current!(plan, reader)

        if String.starts_with?(panel, "private-336-") and
             File.exists?("/Volumes/LLM Models/dictionary/private/STOP-336"),
           do: throw(:stale)

        if String.starts_with?(panel, "matched-v25-") and
             File.exists?("/Volumes/LLM Models/dictionary/private/STOP-V25"),
           do: throw(:stale)

        unless funded?(available.(), reserve * (length(plan.seats) - index)), do: throw(:budget)
        key = panel <> ":" <> seat.slug

        options = [
          request_key: key,
          purpose: :comparison,
          comparison: %{
            arm: seat.slug,
            case: @key <> ":" <> plan.frozen.packet["target"]["word"] <> ":1",
            snapshot: plan.frozen.hash
          },
          actor_id: seat.config.created_by_actor_id,
          inventory: reader,
          binding: seat.binding,
          review_pid: self(),
          max_transport_retries: 0
        ]

        1 = record(panel, "started-" <> seat.slug, %{request_key: key, reserved_ms: reserve})
        result = adapter.(seat, plan.frozen, Keyword.merge(options, deadline(plan)))

        receipt =
          case result do
            {:ok, r} ->
              summary =
                Map.take(r, [
                  :attempt_id,
                  :state,
                  :outcome,
                  :reserved_ms,
                  :packet_hash,
                  :prompt_sha256,
                  :model_config_id,
                  :transport_retries
                ])

              1 =
                record(
                  panel,
                  "receipt-" <> seat.slug,
                  Map.put(summary, :wall_ms, r.metrics["wall_ms"])
                )

              r

            {:error, :timeout} ->
              throw(:timeout)

            _ ->
              throw(:refused)
          end

        inv = current!(plan, reader)
        binding = Enum.at(plan.bindings, index)

        if receipt.outcome == :refused and receipt.state == :completed and
             receipt.request_key == key and receipt.transport_retries == 0 and
             receipt.packet_hash == plan.frozen.hash and receipt.prompt_sha256 == binding.prompt and
             receipt.model_config_id == seat.config.id and
             match?(["invalid_or_stale_evidence_selection" | _], receipt.refusal_reasons) do
          # A settled model answer is an observation, never a valid vote.
          # The evidence and gateway must still pass before the next seat.
          %{
            persona: seat.slug,
            decision: :refused,
            votes: [],
            attempt_id: receipt.attempt_id,
            refusal_reasons: receipt.refusal_reasons
          }
        else
          ballot = decode!(receipt, seat, plan.frozen, binding, key, inv)

          ballot =
            if seat.config.output_contract_version in ~w(pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8) do
              votes =
                for v <- ballot.votes do
                  flags =
                    if v.reason do
                      row = %{
                        "candidate_id" => v.id,
                        "meaning_id" => v.meaning,
                        "relation" => v.relation,
                        "reason" => v.reason,
                        "evidence_ids" => v.evidence_ids
                      }

                      DevilsDictionary.Curation.FactCoverage.citation_checks([row], plan.frozen) ++
                        EvidenceSelection.punctuation_flags(
                          seat.config.output_contract_version,
                          v.reason
                        )
                    else
                      []
                    end

                  Map.put(v, :flags, flags)
                end

              %{ballot | votes: votes}
            else
              ballot
            end

          if (seat.config.output_contract_version == "pilot-v8" and String.starts_with?(panel, "private-336-")) or
               panel in ~w(private-336-nepotism-v4 private-336-nepotism-v5 private-336-nepotism-v6 private-336-nepotism-v7 private-336-nepotism-v8) do
            true =
              PrivatePilot.Reasons.put!(
                plan.frozen.hash,
                seat.slug,
                ballot.votes,
                PrivatePilot.Reasons.socket(
                  if(panel == "private-336-nepotism-v6",
                    do: "pilot-v6",
                    else:
                      PrivatePilot.Reasons.cache_key(
                        seat.config.output_contract_version,
                        plan.frozen.packet["target"]["word"]
                      )
                  )
                )
              )
          end

          1 =
            record(panel, "validated-" <> seat.slug, %{
              decision: ballot.decision,
              abstention_code:
                if(seat.config.output_contract_version == "evidence-selection-v21",
                  do: ballot.notes["abstention_reason"]
                ),
              note_hashes: Map.new(ballot.notes, fn {k, v} -> {k, Digest.sha256(v)} end),
              votes:
                Enum.map(ballot.votes, fn v ->
                  Map.put(
                    Map.delete(v, :reason),
                    :reason_hash,
                    if(v.reason, do: Digest.sha256(v.reason))
                  )
                end)
            })

          ballot
        end
      end

    inv = current!(plan, reader)

    if Enum.any?(ballots, &(&1.decision == :refused)) do
      1 = record(panel, "stopped", %{reason: :invalid})
      {:incomplete, %{ballots: ballots}}
    else
      at = DateTime.utc_now()
      {controls, panel_votes} = Enum.split_with(ballots, &(&1.persona == "generic-editor"))
      ids = Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"])

      adjudicate = fn votes, threshold ->
        if hd(plan.seats).config.output_contract_version in ~w(pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8) do
          apply(PrivatePilot.Decision, :edition, [votes, plan.frozen, at, threshold])
        else
          edition(inv.items, ids, votes, at, threshold)
        end
      end

      result =
        case panel_votes do
          [] -> %{}
          votes -> adjudicate.(votes, 4)
        end

      result =
        case controls do
          [] -> result
          [one] -> Map.put(result, :control, adjudicate.([one], 1))
        end
        |> Map.put(:evaluated_at, DateTime.to_iso8601(at))

      1 = record(panel, "complete", result)
      :ok = verify!(panel, Enum.map(plan.seats, & &1.slug))
      {:ok, Map.put(result, :ballots, ballots)}
    end
  catch
    kind, reason ->
      code =
        if kind == :throw and reason in [:stale, :budget, :timeout, :refused, :invalid],
          do: reason,
          else: :interrupted

      record(panel, "stopped", %{reason: code})
      {:error, code}
  end

  # A use example belongs to one source revision, never just to a spelling.
  def paired?(
        %{
          "revision" => %{"table" => "sense_revisions", "id" => id},
          "source" => source,
          "meaning_ids" => ids
        },
        %{
          "revision" => %{"table" => "sense_revisions", "id" => id},
          "source" => source,
          "meaning_ids" => ids
        }
      )
      when is_integer(id) and is_list(ids) and ids != [], do: true

  def paired?(_, _), do: false

  def sentence?(item) do
    text = get_in(item, ["spans", Access.at(0), "text"]) || ""

    not String.contains?(text, ["...", "…"]) and length(String.split(text)) >= 5 and
      Regex.match?(~r/[.!?]["’”']?$/u, String.trim(text))
  end

  def edition(items, ids, ballots, now, threshold)
      when {length(ballots), threshold} in [{1, 1}, {5, 4}] do
    counts =
      Map.new(ids, fn id ->
        {id,
         Enum.count(ballots, fn b ->
           Enum.any?(b.votes, &(&1.id == id and &1.decision == :yes))
         end)}
      end)

    ranking = rank(counts, ballots)

    Map.merge(highlights(items, ranking, counts, now, threshold), %{
      counts: counts,
      ranking: ranking
    })
  end

  def highlights(items, ranking, counts, now), do: highlights(items, ranking, counts, now, 4)

  defp highlights(items, ranking, counts, now, threshold) do
    by_id = Map.new(items, &{&1["candidate_id"], &1})

    approved = for id <- ranking, Map.fetch!(counts, id) >= threshold, do: Map.fetch!(by_id, id)
    examples = Enum.filter(approved, &(role(&1, now) == :example))
    # Cohort inventory is in reader priority order, independent of candidate IDs.
    priority = items |> Enum.with_index() |> Map.new(fn {i, n} -> {i["candidate_id"], n} end)

    ordered =
      Enum.sort_by(ranking, fn id ->
        item = Map.fetch!(by_id, id)

        case role(item, now) do
          :definition ->
            matched = Enum.filter(examples, &paired?(item, &1))

            {0,
             cond do
               Enum.any?(matched, &sentence?/1) -> 0
               true -> 1
             end, priority[id]}

          :example ->
            {1, if(sentence?(item), do: 0, else: 1),
             if(item["kind"] == "example", do: 0, else: 1)}

          _ ->
            {2, 0, 0}
        end
      end)

    {slots, reasons} =
      Enum.reduce(ordered, {%{}, %{}}, fn id, {slots, why} ->
        item = Map.fetch!(by_id, id)
        role = role(item, now)

        cond do
          Map.fetch!(counts, id) < threshold ->
            {slots, Map.put(why, id, "below consensus")}

          is_binary(role) ->
            {slots, Map.put(why, id, role)}

          role == :example and not paired?(by_id[slots[:definition]], item) ->
            {slots, Map.put(why, id, "no matching selected sense")}

          Map.has_key?(slots, role) ->
            {slots, Map.put(why, id, "lower ranked " <> Atom.to_string(role))}

          true ->
            {Map.put(slots, role, id), Map.put(why, id, "selected " <> Atom.to_string(role))}
        end
      end)

    %{
      selected:
        for(role <- [:definition, :example, :news], Map.has_key?(slots, role), do: slots[role]),
      reasons: reasons
    }
  end

  defp role(%{"kind" => "definition", "source" => s}, _) when s in ~w(wordnet wiktionary),
    do: :definition

  defp role(%{"kind" => "example", "source" => "wordnet", "pilot_role" => "wordnet_usage"}, _),
    do: :example

  defp role(%{"kind" => "example", "source" => "wiktionary"}, _), do: :example

  defp role(%{"kind" => "quotation", "source" => "wiktionary", "pilot_role" => "dated_usage"}, _),
    do: :example

  defp role(%{"kind" => "quotation"}, _), do: "quotation outside current news"

  defp role(%{"kind" => "news", "source" => "guardian"} = item, now) do
    with author when is_binary(author) <- item["attribution"],
         true <- String.trim(author) != "",
         date when is_binary(date) <- item["published_at"],
         {:ok, published, _} <- DateTime.from_iso8601(date),
         expiry when is_binary(expiry) <- item["expires_at"],
         {:ok, expires, _} <- DateTime.from_iso8601(expiry),
         true <- DateTime.compare(expires, now) == :gt,
         true <- DateTime.compare(published, now) != :gt,
         true <- DateTime.compare(published, DateTime.add(now, -30, :day)) != :lt do
      :news
    else
      _ -> "missing attribution or outside news window"
    end
  end

  defp role(%{"source" => "johnson"}, _), do: "historical gloss"
  defp role(%{"source" => "urban-dictionary"}, _), do: "unverified contribution"
  defp role(_, _), do: "unsupported source or genre"

  def current_news?(item, now), do: role(item, now) == :news

  def rank(counts, ballots) do
    Enum.sort_by(Map.keys(counts), fn id ->
      score =
        for b <- ballots, v <- b.votes, v.id == id, reduce: 0 do
          sum -> sum + (Map.get(v, :score) || 0)
        end

      {-counts[id], -score, id}
    end)
  end

  defp current!(plan, reader) do
    inv = reader.()

    unless Digest.term(inv) == plan.inventory_hash and
             EvidencePacket.verify(plan.frozen, inv, DateTime.utc_now()) == :ok,
           do: throw(:stale)

    inv
  end

  defp decode!(r, seat, frozen, binding, key, inv) do
    id = r.attempt_id

    review =
      receive do
        {:evidence_review, ^id, data} -> data
      after
        0 -> throw(:invalid)
      end

    rows = Enum.map(review.selected, &Map.take(&1, @fields))
    decision = if rows == [], do: :abstained, else: :accepted
    notes = Map.get(review, :notes, %{})

    output =
      Map.merge(notes, %{
        "decision" => if(rows == [], do: "abstain", else: "select"),
        "selected" => rows
      })

    graded = seat.config.output_contract_version == "evidence-selection-v22"
    ranked = seat.config.output_contract_version in ~w(pilot-v5 pilot-v7 pilot-v8)
    output = if graded or ranked, do: Map.get(review, :assessments), else: output

    unless r.state == :completed and r.outcome == decision and r.request_key == key and
             r.transport_retries == 0 and
             r.packet_hash == frozen.hash and review.frozen.hash == frozen.hash and
             r.prompt_sha256 == binding.prompt and
             r.model_config_id == seat.config.id and
             length(Enum.uniq_by(rows, & &1["candidate_id"])) == length(rows) and
             is_map(output),
           do: throw(:invalid)

    case EvidenceSelection.validate_contract(
           output,
           frozen,
           inv,
           DateTime.utc_now(),
           EvidenceSelection.expanded_contract(seat.config.output_contract_version)
         ) do
      {:ok, checked} when (not graded and not ranked) or checked == review.selected -> :ok
      _ -> throw(:invalid)
    end

    votes =
      for item <- frozen.packet["candidates"] do
        if graded do
          entry = output[item["candidate_id"]]
          code = entry["verdict"]
          {vote, score} = EvidenceSelection.rating(code)

          %{
            id: item["candidate_id"],
            decision: vote,
            score: score,
            code: code,
            reason: code,
            meaning: entry["meaning_id"],
            evidence_ids: Enum.map(item["spans"], & &1["evidence_id"]),
            relation: "literal"
          }
        else
          case Enum.find(rows, &(&1["candidate_id"] == item["candidate_id"])) do
            nil ->
              %{
                id: item["candidate_id"],
                decision: if(rows == [], do: :abstain, else: :unselected),
                reason: nil
              }

            row ->
              %{
                id: row["candidate_id"],
                decision: :yes,
                meaning: row["meaning_id"],
                evidence_ids: row["evidence_ids"],
                relation: row["relation"],
                reason: row["reason"]
              }
          end
        end
      end

    votes =
      if ranked do
        positions =
          rows |> Enum.with_index(1) |> Map.new(fn {row, i} -> {row["candidate_id"], i} end)

        Enum.map(votes, &Map.put(&1, :rank, positions[&1.id]))
      else
        votes
      end

    %{persona: seat.slug, attempt_id: id, decision: decision, votes: votes, notes: notes}
  end
end
