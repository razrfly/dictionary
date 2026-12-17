defmodule DevilsDictionary.PrivatePilot.Journal do
  @moduledoc "Read-only projection of completed V25 comparisons. No worker or application startup."
  alias DevilsDictionary.{Repo, PrivatePilot}
  alias PrivatePilot.{Cohort, Runner, Worker}
  alias DevilsDictionary.Curation.{Digest, Evidence}

  def names, do: PrivatePilot.names() ++ ["generic-editor"]

  def refresh(items, now) do
    for {_, i} <- items, is_binary(i["expires_at"]) do
      {:ok, expiry, _} = DateTime.from_iso8601(i["expires_at"])
      remaining = DateTime.diff(expiry, now)
      true = remaining > 1
      remaining - 1
    end
    |> Enum.min(fn -> nil end)
  end

  def seat_stats do
    Repo.query!("""
      SELECT substr(v.event,11),count(distinct j.panel),
        count(*) filter(where b->>'decision'='yes' AND (c.data->'selected') ? (b->>'id'))
      FROM private_v25_jobs j
      JOIN pilot_events c ON c.panel=j.panel AND c.event='complete'
      JOIN pilot_events v ON v.panel=j.panel AND v.event LIKE 'validated-%'
      LEFT JOIN LATERAL jsonb_array_elements(v.data->'votes') b ON true
      WHERE j.live AND j.state='done' AND v.data->>'decision' IN ('accepted','abstained')
      GROUP BY v.event
    """).rows
    |> Map.new(fn [name, n, k] -> {name, {n, k}} end)
  end

  def board do
    rows =
      Repo.query!("""
      SELECT j.word,j.state,j.panel,j.failure,c.data->'selected',c.data->'control'->'selected',
        v.data->'selected', coalesce(sum(l.amount_ms) FILTER (WHERE split_part(a.request_key,':',2)<>'generic-editor'),0),
        coalesce(sum(l.amount_ms) FILTER (WHERE split_part(a.request_key,':',2)='generic-editor'),0),
        count(distinct a.id) FILTER (WHERE a.state='completed' AND split_part(a.request_key,':',2)<>'generic-editor')
      FROM private_v25_jobs j
      LEFT JOIN pilot_events c ON c.panel=j.panel AND c.event='complete'
      LEFT JOIN pilot_events v ON v.panel='private-'||j.word||'-4b1-v24' AND v.event='complete'
      LEFT JOIN inference_attempts a ON split_part(a.request_key,':',1)=j.panel
      LEFT JOIN inference_ledger_entries l ON l.attempt_id=a.id AND l.kind='charge'
      WHERE j.live GROUP BY j.fingerprint,c.data,v.data
      """).rows

    by_word =
      Map.new(rows, fn [w, state, key, failure, p, g, v, ms, gm, n] ->
        {w,
         %{
           word: w,
           state: state,
           key: key,
           failure: failure,
           p: p,
           g: g,
           v: v,
           ms: ms,
           gm: gm,
           n: n
         }}
      end)

    Enum.map(Cohort.words(), &Map.fetch!(by_word, &1))
  end

  def page(word, version) when version in ~w(v24 v25) do
    true = word in Cohort.words()

    {inventory, lead} =
      Cohort.with_lead!(
        word,
        if(version == "v25" or word == "nepotism", do: :rich, else: :original)
      )

    inv =
      if version == "v25",
        do: put_in(inventory, [:target, "edition_policy"], Worker.version()),
        else: inventory

    {key, fp} =
      if version == "v25" do
        [[key, fp]] =
          Repo.query!(
            "SELECT panel,fingerprint FROM private_v25_jobs WHERE word=$1 AND live AND state='done'",
            [word]
          ).rows

        {key, fp}
      else
        {Runner.panel_key(word), nil}
      end

    {events, bills} = records(key)
    claim = events["claimed"]

    {events, bills} =
      if version == "v24" do
        {other, charges} = records("control-v25-" <> word <> "-" <> claim["packet"])

        true =
          other["claimed"]["packet"] == claim["packet"] and
            other["claimed"]["candidate_ids"] == claim["candidate_ids"]

        combined =
          Map.merge(other, events)
          |> put_in(["claimed", "bindings"], claim["bindings"] ++ other["claimed"]["bindings"])
          |> put_in(["complete", "control"], other["complete"]["control"])

        {combined, Map.merge(bills, charges)}
      else
        {events, bills}
      end

    project(word, version, inv, lead, key, fp, events, bills)
  end

  defp records(key) do
    events =
      Repo.query!("SELECT event,data FROM pilot_events WHERE panel=$1", [key]).rows
      |> Map.new(fn [k, v] -> {k, v} end)

    costs =
      Repo.query!(
        """
        SELECT split_part(a.request_key,':',2),a.id,sum(l.amount_ms),a.metrics
        FROM inference_attempts a JOIN inference_ledger_entries l ON l.attempt_id=a.id
        WHERE split_part(a.request_key,':',1)=$1 AND a.state='completed' AND l.kind='charge'
        GROUP BY a.id
        """,
        [key]
      ).rows

    true = length(costs) == length(events["claimed"]["bindings"])

    bills =
      Map.new(costs, fn [seat, id, ms, m] ->
        {seat, %{id: id, ms: ms, tokens: m["prompt_eval_count"] + m["eval_count"]}}
      end)

    {events, bills}
  end

  defp project(word, version, inv, lead, key, fp, events, bills) do
    claim = events["claimed"]
    result = events["complete"]
    bindings = claim["bindings"]
    true = Enum.map(bindings, & &1["persona"]) == names()
    pins = for b <- bindings, do: [b["persona"], b["binding"]["binding_hash"], b["config"]]
    original = if version == "v24", do: Enum.take(bindings, 5), else: bindings
    identity = Digest.term([inv, Enum.map(original, & &1["binding"])])

    exact =
      identity == claim["identity"] and
        (version == "v24" or fp == Worker.fingerprint(inv, Digest.term([Worker.version(), pins])))

    if version == "v25", do: true = key == "matched-v25-" <> word <> "-" <> claim["identity"]
    ids = claim["candidate_ids"]
    items = Map.new(inv.items, &{&1["candidate_id"], &1})

    seats =
      for b <- bindings do
        name = b["persona"]
        receipt = events["receipt-" <> name]
        valid = events["validated-" <> name]
        charge = Map.fetch!(bills, name)

        true =
          Map.has_key?(events, "started-" <> name) and receipt["state"] == "completed" and
            receipt["attempt_id"] == charge.id and receipt["packet_hash"] == claim["packet"] and
            receipt["prompt_sha256"] == b["prompt"] and receipt["outcome"] == valid["decision"] and
            valid["decision"] in ["accepted", "abstained"]

        votes = valid["votes"]
        true = Enum.sort(Enum.map(votes, & &1["id"])) == Enum.sort(ids)

        %{
          name: name,
          decision: valid["decision"],
          abstention: valid["abstention_code"],
          model: b["model"],
          cost: charge,
          votes: Map.new(votes, &{&1["id"], &1})
        }
      end

    now = DateTime.utc_now()

    for i <- Enum.reject([lead | inv.items], &is_nil/1) do
      "ok" = Evidence.status(i, i["meaning_ids"], now, :display)
    end

    {panel, [control]} = Enum.split(seats, 5)
    check_counts!(panel, ids, result, 4)
    check_counts!([control], ids, result["control"], 1)

    if exact do
      verify!(panel, inv.items, ids, now, result, 4)
      verify!([control], inv.items, ids, now, result["control"], 1)
    end

    # A historical ballot is metadata. Never reconstruct lost news from an old receipt.
    visible =
      Map.filter(items, fn {id, item} ->
        id in ids and (exact or matching_revision?(item, seats))
      end)

    if version == "v25" do
      [[true]] =
        Repo.query!(
          "select exists(select 1 from private_v25_jobs where live and state='done' and panel=$1)",
          [key]
        ).rows
    end

    view = Digest.term([key, claim["packet"], version, exact, visible, lead, result])

    %{
      key: key,
      view: view,
      version: version,
      exact: exact,
      word: word,
      lead: lead,
      plain: Enum.filter(inv.items, &Map.has_key?(visible, &1["candidate_id"])),
      items: visible,
      ids: ids,
      claim: claim,
      result: result,
      seats: seats
    }
  end

  def matching_revision?(item, seats) do
    item["source"] in ["wordnet", "wiktionary"] and item["revision"]["table"] == "sense_revisions" and
      Enum.all?(seats, fn s ->
        v = Map.fetch!(s.votes, item["candidate_id"])

        v["meaning"] in item["meaning_ids"] and
          v["evidence_ids"] == Enum.map(item["spans"], & &1["evidence_id"])
      end)
  end

  def check_counts!(panel, ids, result, threshold) do
    true = length(Enum.uniq_by(panel, & &1.name)) == if(threshold == 4, do: 5, else: 1)

    counts =
      Map.new(ids, fn id -> {id, Enum.count(panel, &(&1.votes[id]["decision"] == "yes"))} end)

    true =
      counts == result["counts"] and
        Enum.all?(result["selected"], &(Map.fetch!(counts, &1) >= threshold))
  end

  def verify!(seats, items, ids, now, result, threshold) do
    ballots =
      for seat <- seats do
        %{
          votes:
            for {id, v} <- seat.votes do
              %{
                id: id,
                score: v["score"],
                decision: if(v["decision"] == "yes", do: :yes, else: :unselected)
              }
            end
        }
      end

    computed = Runner.edition(items, ids, ballots, now, threshold)
    true = Enum.all?(computed, fn {k, v} -> result[Atom.to_string(k)] == v end)
    :ok
  end
end
