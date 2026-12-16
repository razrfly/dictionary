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
    execute(plan, reader, adapter, budget, "mock-verified-" <> plan.id)
  end

  # No CLI or page invokes this function. Global admission must include other
  # partitions, setup, cleanup and concurrent reservations on every check.
  def authorized(plan, reader, context, %{
        approved_packet: hash,
        approved_requests: requests,
        day: day,
        remaining_ms: remaining
      }) do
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
    panel = panel_key(word)
    :ok = stage_ready!(word)
    execute(plan, reader, adapter, available, panel)
  end

  def panel_key("nepotism"), do: @key

  def panel_key(word) do
    true = word in DevilsDictionary.PrivatePanel.pilot()
    "private-" <> word <> "-4b1"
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
          ["stage-" <> to_string(gate)]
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
      record("stage-" <> to_string(n), "review-pass", %{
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

  def verify!(panel) do
    expected =
      ["claimed", "complete"] ++
        for slug <- PrivatePilot.names(),
            prefix <- ~w(started receipt validated),
            do: prefix <> "-" <> slug

    rows = Repo.query!("SELECT event FROM pilot_events WHERE panel=$1", [panel]).rows
    true = Enum.sort(List.flatten(rows)) == Enum.sort(expected)
    :ok
  end

  defp execute(plan, reader, adapter, available, panel) do
    :ok = PrivatePilot.check!(plan.seats)
    inv = reader.()
    ^plan = PrivatePilot.seal!(inv, plan.seats, plan.frozen)
    reserve = Endpoint.reservation_ms()

    cond do
      not funded?(available.(), reserve * 5) ->
        {:error, :budget}

      record(panel, "claimed", %{
        identity: plan.id,
        packet: plan.frozen.hash,
        bindings: plan.bindings,
        candidate_ids: Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"]),
        excluded:
          Enum.map(plan.frozen.packet["omitted"], &Map.take(&1, ["candidate_id", "reason"])),
        reserved_ms: reserve * 5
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
        unless funded?(available.(), reserve * (5 - index)), do: throw(:budget)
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
        result = adapter.(seat, plan.frozen, options)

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

          1 =
            record(panel, "validated-" <> seat.slug, %{
              decision: ballot.decision,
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

    current!(plan, reader)

    if Enum.any?(ballots, &(&1.decision == :refused)) do
      1 = record(panel, "stopped", %{reason: :invalid})
      {:incomplete, %{ballots: ballots}}
    else
      counts =
        for item <- plan.frozen.packet["candidates"], into: %{} do
          {item["candidate_id"],
           Enum.count(ballots, fn b ->
             Enum.any?(b.votes, &(&1.id == item["candidate_id"] and &1.decision == :yes))
           end)}
        end

      selected = for {id, n} <- counts, n >= 4, do: id
      1 = record(panel, "complete", %{counts: counts, selected: selected})
      :ok = verify!(panel)
      {:ok, %{counts: counts, selected: selected, ballots: ballots}}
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
    output = %{"decision" => if(rows == [], do: "abstain", else: "select"), "selected" => rows}

    unless r.state == :completed and r.outcome == decision and r.request_key == key and
             r.transport_retries == 0 and
             r.packet_hash == frozen.hash and review.frozen.hash == frozen.hash and
             r.prompt_sha256 == binding.prompt and
             r.model_config_id == seat.config.id and
             length(Enum.uniq_by(rows, & &1["candidate_id"])) == length(rows) and
             match?(
               {:ok, _},
               EvidenceSelection.validate_contract(
                 output,
                 frozen,
                 inv,
                 DateTime.utc_now(),
                 seat.config.output_contract_version
               )
             ),
           do: throw(:invalid)

    votes =
      for item <- frozen.packet["candidates"] do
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

    %{persona: seat.slug, attempt_id: id, decision: decision, votes: votes}
  end
end
