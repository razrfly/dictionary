defmodule DevilsDictionary.PrivatePilot.Stage336 do
  @moduledoc "One private matched packet and a time-limited, loopback-only review."
  alias DevilsDictionary.PrivatePilot
  alias PrivatePilot.{Browser, Cohort, Decision, Journal, Runner, Window, Worker}
  alias DevilsDictionary.Curation.{Digest, Evidence, Runtime.EvidencePacket}
  @root "/Volumes/LLM Models/dictionary/private/"
  @key "private-336-nepotism-v3"

  defp current do
    false = Worker.stopped?() or File.exists?(@root <> "STOP-336")
    {inv, lead} = Cohort.with_lead!("nepotism", :rich)

    items =
      Enum.reject(inv.items, fn item ->
        item["kind"] == "news" and
          not Enum.any?(item["spans"], &Decision.ordinary_usage?(&1["text"], "nepotism"))
      end)

    {put_in(%{inv | items: items}, [:target, "edition_policy"], "pilot-v3"), lead}
  end

  def start!(mode, seats, context) do
    :ok = Runner.verify!(Runner.panel_key("nepotism"))
    false = File.exists?(@root <> "pilot-" <> @key <> "-start.json")
    reader = fn -> elem(current(), 0) end
    inv = reader.()
    plan = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
    @key = Runner.job_key(plan)
    ^inv = reader.()
    :ok = EvidencePacket.verify(plan.frozen, inv, DateTime.utc_now())
    candidates = plan.frozen.packet["candidates"]

    IO.inspect(
      {Enum.frequencies_by(candidates, & &1["kind"]), length(plan.bindings), plan.frozen.hash}
    )

    true = length(candidates) >= 4 and length(plan.bindings) == 6

    if mode == "--compact336-v3-run" do
      {:ok, _} = Application.ensure_all_started(:bandit)
      {:ok, socket} = :gen_tcp.listen(4597, [:binary, ip: {127, 0, 0, 1}])
      :ok = :gen_tcp.close(socket)

      case Window.matched!(reader, plan, context) do
        {:ok, %{ballots: ballots}} ->
          :persistent_term.put(__MODULE__, {plan, ballots})
          p = page("nepotism", "pilot-v3")

          opts = %{
            dir: @root <> "ratings-336",
            secret: :crypto.strong_rand_bytes(32),
            store: __MODULE__,
            port: 4597
          }

          {:ok, _} = Bandit.start_link(plug: {Browser, opts}, ip: {127, 0, 0, 1}, port: 4597)
          IO.puts("Owner review ready")
          Process.sleep(1000 * min(Journal.refresh(p.items, DateTime.utc_now()) || 86400, 86400))

        {:incomplete, %{ballots: b}} ->
          IO.inspect(Enum.map(b, &Map.take(&1, [:persona, :decision, :refusal_reasons])))

        {:error, code} ->
          IO.inspect({:stopped, code})
      end
    end
  end

  def page("nepotism", "pilot-v3") do
    {inv, lead} = current()
    now = DateTime.utc_now()
    {events, bills} = Journal.records(@key)
    claim = events["claimed"]
    ids = claim["candidate_ids"]
    true = Enum.map(claim["bindings"], & &1["persona"]) == Journal.names()
    true = claim["identity"] == Digest.term([inv, Enum.map(claim["bindings"], & &1["binding"])])

    {frozen, ballots, archived} =
      case :persistent_term.get(__MODULE__, nil) do
        nil ->
          items = Map.new(inv.items, &{&1["candidate_id"], &1})
          candidates = Enum.map(ids, &Map.fetch!(items, &1))
          true = length(Enum.uniq(ids)) == length(ids)

          ballots =
            for name <- Journal.names() do
              valid = events["validated-" <> name]
              true = valid["decision"] in ~w(accepted abstained)
              true = Enum.map(valid["votes"], & &1["id"]) == ids

              votes =
                for v <- valid["votes"] do
                  item = items[v["id"]]

                  case v["decision"] do
                    "yes" ->
                      true =
                        v["meaning"] in item["meaning_ids"] and
                          v["evidence_ids"] == Enum.map(item["spans"], & &1["evidence_id"])

                      true =
                        is_binary(v["reason_hash"]) and
                          v["relation"] in ~w(literal reported_event editorial_analogy)

                      %{decision: :yes, id: v["id"], meaning: v["meaning"]}

                    skip when skip in ~w(unselected abstain) ->
                      %{decision: :skip, id: v["id"]}
                  end
                end

              %{
                persona: name,
                decision: valid["decision"],
                votes: votes,
                attempt_id: bills[name].id
              }
            end

          {%{packet: %{"candidates" => candidates, "target" => inv.target}}, ballots, true}

        {plan, ballots} ->
          true = Digest.term(inv) == plan.inventory_hash
          :ok = EvidencePacket.verify(plan.frozen, inv, now)
          true = claim["packet"] == plan.frozen.hash and claim["identity"] == plan.id
          true = claim["bindings"] == json(plan.bindings)
          true = ids == Enum.map(plan.frozen.packet["candidates"], & &1["candidate_id"])
          {plan.frozen, ballots, false}
      end

    plain = Enum.filter(inv.items, &(&1["candidate_id"] in ids))

    for i <- Enum.reject([lead | plain], &is_nil/1),
        do: "ok" = Evidence.status(i, i["meaning_ids"], now, :display)

    seats =
      for {b, binding} <- Enum.zip(ballots, claim["bindings"]) do
        name = b.persona
        charge = Map.fetch!(bills, name)
        receipt = events["receipt-" <> name]
        valid = events["validated-" <> name]

        true =
          name == binding["persona"] and receipt["prompt_sha256"] == binding["prompt"] and
            receipt["packet_hash"] == claim["packet"] and charge.id == b.attempt_id and
            charge.id == receipt["attempt_id"] and receipt["transport_retries"] == 0 and
            receipt["outcome"] == valid["decision"] and valid["decision"] == to_string(b.decision)

        votes =
          Map.new(b.votes, fn v ->
            saved = Enum.find(valid["votes"], &(&1["id"] == v.id))

            if archived do
              {v.id, saved}
            else
              true = Map.delete(saved, "reason_hash") == json(Map.delete(v, :reason))
              true = saved["reason_hash"] == if(v.reason, do: Digest.sha256(v.reason))

              {v.id, Map.merge(saved, %{"reason" => v.reason, "flags" => v.flags})}
            end
          end)

        %{
          name: name,
          cost: charge,
          decision: valid["decision"],
          abstention: nil,
          model: binding["model"],
          votes: votes
        }
      end

    result = events["complete"]
    {panel, control} = Enum.split(ballots, 5)
    edition = Decision.edition(panel, frozen, now, 4)
    true = json(edition) == Map.drop(result, ["evaluated_at", "control"])
    true = json(Decision.edition(control, frozen, now, 1)) == result["control"]

    %{
      word: "nepotism",
      key: @key,
      exact: true,
      archived: archived,
      view: Digest.term([@key, claim, result, archived]),
      version: "pilot-v3",
      lead: lead,
      plain: plain,
      items: Map.new(plain, &{&1["candidate_id"], &1}),
      ids: ids,
      claim: claim,
      seats: seats,
      result: display(result, ids)
    }
  end

  def display(result, ids) do
    rows = Enum.uniq_by(result["receipt"], & &1["id"])
    by_id = Map.new(rows, &{&1["id"], &1})
    ordered = Enum.map(rows, & &1["id"])

    Map.merge(result, %{
      "support" => Map.new(rows, &{&1["id"], &1["voters"]}),
      "ranking" => ordered ++ (ids -- ordered),
      "counts" => Map.new(ids, &{&1, length(by_id[&1]["voters"] || [])}),
      "reasons" => Map.new(ids, &{&1, by_id[&1]["status"] || "unselected"})
    })
  end

  defp json(x), do: Jason.decode!(Jason.encode!(x))
end
