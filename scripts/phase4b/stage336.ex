defmodule DevilsDictionary.PrivatePilot.Stage336 do
  @moduledoc "One private matched packet and a time-limited, loopback-only review."
  alias DevilsDictionary.PrivatePilot
  alias PrivatePilot.{Cohort, Decision, Journal, Runner, Window, Worker}
  alias DevilsDictionary.Curation.{Digest, Evidence, Runtime.EvidencePacket}
  @root "/Volumes/LLM Models/dictionary/private/"
  @key "private-336-nepotism-v8"

  defp current(version, word \\ "nepotism") do
    false = Worker.stopped?() or File.exists?(@root <> "STOP-336")
    {inv, lead} = Cohort.with_lead!(word, :rich)

    items =
      Enum.reject(inv.items, fn item ->
        item["kind"] == "news" and
          (not Enum.any?(item["spans"], &Decision.ordinary_usage?(&1["text"], word)) or
             (word != "nepotism" and
                Enum.any?(
                  item["spans"],
                  &Regex.match?(
                    ~r/['’]s (?:corruption|hypocrisy|scandal)|accus\w*|alleg\w*|indict\w*/iu,
                    &1["text"]
                  )
                )))
      end)

    {put_in(%{inv | items: items}, [:target, "edition_policy"], version), lead}
  end

  def start!(mode, seats, context) do
    :ok = Runner.verify!(Runner.panel_key("nepotism"))
    false = File.exists?(@root <> "pilot-" <> @key <> "-start.json")
    reader = fn -> elem(current("pilot-v8"), 0) end
    inv = reader.()

    [[prior]] =
      DevilsDictionary.Repo.query!("select data from pilot_events where panel=$1 and event=$2", [
        "private-336-nepotism-v7",
        "claimed"
      ]).rows

    baseline = put_in(inv, [:target, "edition_policy"], "pilot-v7")

    true =
      prior["identity"] == Digest.term([baseline, Enum.map(prior["bindings"], & &1["binding"])])

    plan = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
    @key = Runner.job_key(plan)
    ^inv = reader.()
    :ok = EvidencePacket.verify(plan.frozen, inv, DateTime.utc_now())
    candidates = plan.frozen.packet["candidates"]

    true = prior["candidate_ids"] == Enum.map(candidates, & &1["candidate_id"])

    IO.inspect(
      {Enum.frequencies_by(candidates, & &1["kind"]), length(plan.bindings), plan.frozen.hash}
    )

    true = length(candidates) >= 4 and length(plan.bindings) == 6

    if mode == "--compact336-v8-run" do
      true = PrivatePilot.Reasons.ready?(PrivatePilot.Reasons.socket("pilot-v8"))

      case Window.matched!(reader, plan, context) do
        {:ok, _} ->
          p = page("nepotism", "pilot-v8")
          IO.inspect({:verified, length(p.seats), length(p.result["selected"])})

        {:incomplete, %{ballots: b}} ->
          IO.inspect(Enum.map(b, &Map.take(&1, [:persona, :decision, :refusal_reasons])))

        {:error, code} ->
          IO.inspect({:stopped, code})
      end
    end
  end

  @stage2 ~w(corruption hypocrisy scandal propaganda ambition influence fashion morality wisdom)
  @stage3 ~w(vanity greed envy cowardice fame celebrity privilege truth justice freedom)
  def cohort!(mode, word, seats, context) when word in @stage2 or word in @stage3 do
    key = "private-336-#{word}-v8"
    false = File.exists?(@root <> "pilot-" <> key <> "-start.json")
    reader = fn -> elem(current("pilot-v8", word), 0) end
    inv = reader.()
    plan = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
    ^key = Runner.job_key(plan)
    ^inv = reader.()
    :ok = EvidencePacket.verify(plan.frozen, inv, DateTime.utc_now())

    choices =
      Enum.reject(
        plan.frozen.packet["candidates"],
        &DevilsDictionary.Curation.RankedBallot.disputed?/1
      )

    IO.inspect(
      {word, inv.target["fixed_lead_id"], Enum.frequencies_by(choices, & &1["kind"]),
       length(choices)}
    )

    cond do
      length(choices) < 4 ->
        IO.puts("THIN")

      mode == "--compact336-v8-check" ->
        IO.puts("READY")

      mode == "--compact336-v8-run" ->
        true = File.regular?(@root <> "336-v8/approved-stage2")
        if word in @stage3, do: true = File.regular?(@root <> "336-v8/verified-stage3")
        true = PrivatePilot.Reasons.ready?(PrivatePilot.Reasons.socket({:v8, word}))

        case Window.matched!(reader, plan, context) do
          {:ok, _} ->
            p = page(word, "pilot-v8")

            IO.inspect(
              {:verified, word, length(p.seats), p.result["selected"],
               p.result["control"]["selected"]}
            )

          {:incomplete, %{ballots: b}} ->
            IO.inspect(Enum.map(b, &Map.take(&1, [:persona, :decision, :refusal_reasons])))

          {:error, code} ->
            raise "stopped #{inspect(code)}"
        end
    end
  end

  def cache!(word \\ "nepotism") do
    {inv, _} = current("pilot-v8", word)
    now = DateTime.utc_now()
    seconds = Journal.refresh(Map.new(inv.items, &{&1["candidate_id"], &1}), now) || 86400

    PrivatePilot.Reasons.run!(
      DateTime.to_unix(now) + min(seconds, 86400),
      PrivatePilot.Reasons.cache_key("pilot-v8", word)
    )
  end

  def page(word, version)
      when version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8) do
    true = word == "nepotism" or (version == "pilot-v8" and word in (@stage2 ++ @stage3))
    key = "private-336-#{word}-" <> String.replace_prefix(version, "pilot-", "")
    {inv, lead} = current(if(version == "pilot-v6", do: "pilot-v5", else: version), word)
    now = DateTime.utc_now()
    {events, bills} = Journal.records(key)
    claim = events["claimed"]
    ids = claim["candidate_ids"]
    true = Enum.map(claim["bindings"], & &1["persona"]) == Journal.names()
    true = claim["identity"] == Digest.term([inv, Enum.map(claim["bindings"], & &1["binding"])])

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

                %{decision: :yes, id: v["id"], meaning: v["meaning"], rank: v["rank"]}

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

    frozen = %{packet: %{"candidates" => candidates, "target" => inv.target}}
    archived = version == "pilot-v3"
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

        reasons =
          if archived,
            do: %{},
            else:
              PrivatePilot.Reasons.read!(
                claim["packet"],
                name,
                valid["votes"],
                PrivatePilot.Reasons.socket(PrivatePilot.Reasons.cache_key(version, word))
              )

        if version in ~w(pilot-v5 pilot-v6 pilot-v7 pilot-v8) do
          selected = Enum.filter(valid["votes"], &(&1["decision"] == "yes"))

          true =
            length(selected) <= 4 and
              Enum.sort(Enum.map(selected, & &1["rank"])) == Enum.to_list(1..length(selected)//1)

          for vote <- selected do
            true =
              vote["relation"] ==
                DevilsDictionary.Curation.RankedBallot.relation(items[vote["id"]])

            true =
              DevilsDictionary.Curation.RankedBallot.supported?(
                items[vote["id"]],
                reasons[vote["id"]],
                version
              )
          end
        end

        votes =
          Map.new(valid["votes"], fn v -> {v["id"], Map.put(v, "reason", reasons[v["id"]])} end)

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
      word: word,
      key: key,
      exact: true,
      archived: archived and version == "pilot-v3",
      view: Digest.term([key, claim, result, archived]),
      version: version,
      lead: lead,
      plain: plain,
      items: Map.new(plain, &{&1["candidate_id"], &1}),
      ids: ids,
      claim: claim,
      seats: seats,
      withheld:
        if(version in ~w(pilot-v5 pilot-v6 pilot-v7 pilot-v8),
          do:
            for(
              i <- plain,
              DevilsDictionary.Curation.RankedBallot.disputed?(i),
              do: i["candidate_id"]
            ),
          else: []
        ),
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
