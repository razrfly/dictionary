defmodule DevilsDictionary.Preview338.Flow do
  @moduledoc "Private partition only. Oban owns admission, Runtime.Gateway owns the single slot."
  alias DevilsDictionary.{
    Repo,
    RefreshFixtures,
    RuntimeFixtures,
    Fixtures,
    WordFixtures,
    CurationFixtures
  }

  alias DevilsDictionary.Curation.{Refresh, Digest, RefreshState}
  alias DevilsDictionary.Curation.Runtime.{Gateway, ModelConfig}
  alias DevilsDictionary.Preview338.Packet

  @service "fixture-338"
  @word "serendipity"
  def install! do
    :test = Mix.env()
    true = String.starts_with?(Repo.config()[:database], "devils_dictionary_test")

    Repo.query!(
      "CREATE TABLE IF NOT EXISTS fixture338 (id integer primary key check(id=1), body jsonb not null)"
    )

    Application.put_env(:devils_dictionary, :curation_pilot_pages, [@word])
    Application.put_env(:devils_dictionary, :preview_338, {@word, &__MODULE__.check/2})
  end

  defp seed(now) do
    %{sources: sources} = Fixtures.seed_catalog!()
    ctx = %{sources: sources}
    word = WordFixtures.word!(ctx, @word, ["wiktionary"], scope: nil)
    [{_, _, _, gloss} | examples] = Packet.items()

    sense =
      WordFixtures.sense!(ctx, word, "wiktionary",
        gloss: gloss,
        examples:
          Enum.map(examples, fn {_, k, s, t} -> %{"text" => t, "ref" => s, "type" => k} end)
      )

    {config, _} = CurationFixtures.enabled_default!(CurationFixtures.account([:reviewer]))

    composition =
      RefreshFixtures.provision!(
        %{configuration: config, author: CurationFixtures.account([:contributor])},
        [word]
      )

    models =
      Map.new(~w(atlas reed), fn key ->
        {key,
         RuntimeFixtures.model_config!(%{
           slug: "preview-338-" <> key,
           tag: key,
           model_name: "fixture:" <> key
         })}
      end)

    state = %{
      "composition" => composition.id,
      "sense" => sense.object_id,
      "bindings" => Packet.bind(models),
      "revision" => 1,
      "withdrawn" => [],
      "observed" => DateTime.to_iso8601(now),
      "expiry" => DateTime.to_iso8601(DateTime.add(now, 30, :day)),
      "disabled" => [],
      "hold" => false,
      "veto" => false,
      "limit" => 1_800_000,
      "edition" => nil,
      "status" => "pending"
    }

    # Synchronous fixture providers arrive inside the first barrier.
    state = collect(state, 30, [{0, 1}, {4, 1}, {18, 1}])
    Repo.query!("INSERT INTO fixture338 VALUES (1,$1)", [state])
    state
  end

  def state(lock \\ false) do
    case Repo.query!(
           "SELECT body FROM fixture338 WHERE id=1" <> if(lock, do: " FOR UPDATE", else: "")
         ).rows do
      [] -> nil
      [[s]] -> s
    end
  end

  defp save(s) do
    %{num_rows: 1} = Repo.query!("UPDATE fixture338 SET body=$1 WHERE id=1", [s])
    s
  end

  # Simulated provider response seconds after source collection began.
  # All events beyond the 30s barrier coalesce into one successor.
  def collect(s, elapsed, arrivals) do
    ready = Enum.filter(arrivals, fn {sec, _} -> sec <= min(elapsed, 30) end)
    late = Enum.filter(arrivals, fn {sec, _} -> sec > 30 and sec <= elapsed end)
    follow = elapsed >= 90 and late != [] and not Map.get(s, "late_done", false)
    accepted = if follow, do: ready ++ late, else: ready

    next =
      Enum.reduce(accepted, s, fn {_, v}, acc ->
        Map.put(acc, "revision", max(acc["revision"], v))
      end)

    if follow, do: Map.put(next, "late_done", true), else: next
  end

  def arrivals(elapsed, events, now), do: change(&collect(&1, elapsed, events), now)

  def change(fun, now \\ DateTime.utc_now()) do
    Repo.transaction(fn ->
      s = state()

      Repo.query!("SELECT id FROM curation_refresh_states WHERE composition_id=$1 FOR UPDATE", [
        s["composition"]
      ])

      s = state(true)
      next = fun.(s)

      if next != s do
        Refresh.mark_dirty([s["composition"]], "candidate_added", now: now)
        save(next)
      end
    end)
  end

  def visit(now \\ DateTime.utc_now()) do
    {:ok, s} =
      Repo.transaction(fn ->
        Repo.query!("SELECT pg_advisory_xact_lock(338,1)")
        state() || seed(now)
      end)

    if eligible?(s, now), do: RefreshFixtures.visit!(@word, public?: false, now: now)
    view(now)
  end

  def view(now \\ DateTime.utc_now()) do
    s = state()
    row = Repo.get_by(RefreshState, composition_id: s["composition"])
    p = Packet.freeze(s, now)
    e = s["edition"]

    cond do
      not eligible?(s, now) or (row && row.state == :suppressed) ->
        {:blocked, nil}

      e && e["hash"] == hash(s, p) && row && row.dirty_at == nil &&
          row.input_fingerprint == e["inputs"] ->
        case verified(s, p, e, now) do
          {:ok, result} ->
            {:ready, %{packet: p, result: result, edition: e, bindings: s["bindings"]}}

          _ ->
            {:blocked, nil}
        end

      true ->
        {if(row, do: row.state, else: :pending), p}
    end
  end

  defp verified(s, p, e, now) do
    inputs = Refresh.inputs(%{composition_id: s["composition"]}, @word)

    valid =
      length(e["trace"]) == length(Packet.seats()) and
        Enum.zip(s["bindings"], e["trace"])
        |> Enum.all?(fn {b, t} ->
          a = Repo.get(DevilsDictionary.Curation.Runtime.Attempt, t["id"])

          a != nil and a.state == :completed and a.outcome == :accepted and
            a.packet_hash == e["hash"] and
            a.request_key == "fixture338-" <> e["hash"] <> "-" <> b["seat"] and
            a.model_config_id == b["model"] and
            b["seat"] == t["seat"] and b["adapter"] == t["adapter"] and
            a.result["rows"] == e["rows"][b["seat"]] and a.metrics["ms"] == t["ms"] and
            a.metrics["switch_ms"] == t["switch_ms"]
        end)

    if valid and inputs.fingerprint == e["inputs"] and is_nil(inputs.published_version_id),
      do: Packet.decide(p, e["rows"], now),
      else: {:error, :stale}
  end

  defp eligible?(s, t),
    do:
      not stopped?() and not s["hold"] and not s["veto"] and s["disabled"] == [] and
        not is_nil(Packet.freeze(s, t))

  defp stopped? do
    case Application.get_env(:devils_dictionary, :fixture338_stop) do
      nil -> false
      file -> File.exists?(file)
    end
  end

  defp hash(s, p), do: Digest.term([p.items, s["bindings"], "panel_v1", s["composition"]])
  def check(claim, @word), do: run(claim, DateTime.utc_now(), fn _ -> :ok end, true)

  def run(claim, now, hook \\ fn _ -> :ok end, realtime \\ false) do
    s = state()
    p = Packet.freeze(s, now)
    inputs = Refresh.inputs(claim, @word)

    with true <- s["composition"] == claim.composition_id and eligible?(s, now),
         true <- Enum.map(s["bindings"], & &1["seat"]) == Packet.seats(),
         {:ok, rows, trace} <- assess(s, p, now, hook),
         {:ok, _} <- Packet.decide(p, rows, now) do
      hook.(:commit)
      finish = DateTime.add(now, Enum.sum(Enum.map(trace, & &1["ms"])), :millisecond)

      finish =
        if realtime and DateTime.after?(DateTime.utc_now(), finish),
          do: DateTime.utc_now(),
          else: finish

      result =
        Refresh.write(claim, inputs, [now: finish], fn row, c ->
          latest = state(true)
          live = Packet.freeze(latest, finish)

          if live && eligible?(latest, finish) && hash(latest, live) == hash(s, p) &&
               row.dirty_seq == row.run_dirty_seq && is_nil(c.current_published_version_id) &&
               Refresh.inputs(claim, @word).fingerprint == inputs.fingerprint do
            edition = %{
              "hash" => hash(s, p),
              "inputs" => inputs.fingerprint,
              "rows" => rows,
              "trace" => trace,
              "revision" => s["revision"]
            }

            save(%{latest | "edition" => edition, "status" => "ready"})
            {:complete, nil, :private}
          else
            {:error, :stale}
          end
        end)

      if result == {:error, :stale},
        do: Refresh.fail(claim, "fixture source changed", now: finish)

      result
    else
      _ ->
        Refresh.fail(claim, "fixture panel unavailable", now: now)
        {:error, :deferred}
    end
  end

  defp assess(s, p, now, hook) do
    Enum.reduce_while(s["bindings"], {:ok, %{}, []}, fn binding, {:ok, rows, trace} ->
      previous = List.last(trace)
      switch = if previous && previous["adapter"] != binding["adapter"], do: 7, else: 0
      t = DateTime.add(now, Enum.sum(Enum.map(trace, & &1["ms"])), :millisecond)

      case call(s, p, binding, t, switch, hook) do
        {:ok, a} ->
          receipt =
            Map.merge(a.metrics, %{
              "adapter" => binding["adapter"],
              "id" => a.id,
              "seat" => binding["seat"]
            })

          {:cont, {:ok, Map.put(rows, binding["seat"], a.result["rows"]), trace ++ [receipt]}}

        _ ->
          {:halt, {:error, :unavailable}}
      end
    end)
  end

  defp call(s, p, b, t, switch, hook) do
    model = Repo.get!(ModelConfig, b["model"])
    frozen = %{hash: hash(s, p), bytes: byte_size(Jason.encode!(p.items))}

    opts = [
      service_key: @service,
      actor_id: model.created_by_actor_id,
      now: t,
      request_key: "fixture338-" <> frozen.hash <> "-" <> b["seat"],
      daily_budget_ms: s["limit"],
      deadline_ms: 100,
      reservation_margin_ms: 10,
      max_transport_retries: 0
    ]

    latest = state()

    with true <-
           eligible?(latest, t) and latest["revision"] == s["revision"] and
             latest["bindings"] == s["bindings"],
         true <-
           model.manifest_digest == b["artifact"] and
             model.model_name == "fixture:" <> b["adapter"],
         true <- b["adapter"] not in s["disabled"],
         {:ok, a} <- Gateway.admit(model, frozen, opts),
         {:ok, d} <- Gateway.dispatch(a, opts) do
      hook.({:dispatch, b["seat"]})
      rows = Packet.ballot(b, p)
      cost = switch + if(b["adapter"] == "atlas", do: 12, else: 15)

      Gateway.complete(
        d,
        %{
          outcome: :accepted,
          result: %{"rows" => rows},
          metrics: %{"ms" => cost, "switch_ms" => switch}
        },
        Keyword.put(opts, :now, DateTime.add(t, cost, :millisecond))
      )
    else
      {:replay, %{state: :completed, outcome: :accepted} = a} -> {:ok, a}
      _ -> {:error, :unavailable}
    end
  end
end
