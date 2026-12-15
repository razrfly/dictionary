defmodule DevilsDictionary.Sources.EvidenceLifecycle do
  @moduledoc "Coalesced bounded source retrieval; no inference or publication. All network runs outside row locks."
  import Ecto.Query
  alias DevilsDictionary.{Repo, Sources}
  alias DevilsDictionary.Sources.{EvidenceFetch, SourceRecord}
  alias DevilsDictionary.Curation.Digest
  alias DevilsDictionary.Discovery.Policy

  def admit(kind, term, ids, opts \\ []) when kind in ["crowd", "identity"] do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    ids = ids |> Enum.uniq() |> Enum.sort()
    slug = if kind == "crowd", do: "urban-dictionary", else: "wikidata"
    source = Sources.get_source_by_slug(slug)
    valid_ids? = ids != [] and length(ids) <= 12 and Enum.all?(ids, &(is_integer(&1) and &1 > 0))

    valid_ids? =
      valid_ids? and
        Repo.aggregate(
          from(l in DevilsDictionary.Registry.Lexeme, where: l.object_id in ^ids),
          :count
        ) == length(ids)

    if source && source.active && valid_ids? do
      key = Digest.term(%{ids: ids, kind: kind})

      Repo.transaction(fn ->
        Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1,0))", ["evidence:" <> key])
        Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended('evidence:queue',0))", [])
        held = Repo.get_by(EvidenceFetch, source_id: source.id, scope_key: key)

        cond do
          held && held.state in ["queued", "running"] &&
              (active_job?(held) || later?(held.lease_until, now)) ->
            {:coalesced, held}

          held && later?(held.retry_after, now) && cached_payload?(held, now) ->
            {:cached, held}

          outstanding_count(now) >= 100 ->
            {:deferred, :queue_full}

          true ->
            attrs = %{
              source_id: source.id,
              scope_key: key,
              kind: kind,
              term: term,
              lexeme_ids: ids,
              state: "queued",
              generation: if(held, do: held.generation + 1, else: 1),
              lease_until: DateTime.add(now, 60),
              retry_after: nil,
              outcome: nil
            }

            fetch =
              if held,
                do: Repo.update!(Ecto.Changeset.change(held, attrs)),
                else: Repo.insert!(struct(EvidenceFetch, attrs))

            if Keyword.get(opts, :enqueue, true) do
              %{fetch_id: fetch.id, generation: fetch.generation}
              |> DevilsDictionary.Sources.EvidenceFetchWorker.new()
              |> Oban.insert!()
            end

            {:admitted, fetch}
        end
      end)
    else
      {:error, :source_unavailable}
    end
  end

  defp active_job?(f) do
    Repo.exists?(
      from j in Oban.Job,
        where:
          j.worker == "DevilsDictionary.Sources.EvidenceFetchWorker" and
            j.state in ["available", "scheduled", "executing", "retryable"],
        where:
          fragment("?->>'fetch_id' = ?", j.args, ^Integer.to_string(f.id)) and
            fragment("?->>'generation' = ?", j.args, ^Integer.to_string(f.generation))
    )
  end

  defp outstanding_count(now) do
    [[count]] =
      Repo.query!(
        """
          SELECT (SELECT count(*) FROM oban_jobs j
            WHERE j.worker='DevilsDictionary.Sources.EvidenceFetchWorker'
              AND j.state IN ('available','scheduled','executing','retryable')) +
            (SELECT count(*) FROM evidence_fetches f WHERE f.state IN ('queued','running') AND f.lease_until>$1
              AND NOT EXISTS(SELECT 1 FROM oban_jobs j
                WHERE j.worker='DevilsDictionary.Sources.EvidenceFetchWorker'
                  AND j.state IN ('available','scheduled','executing','retryable')
                  AND j.args->>'fetch_id'=f.id::text AND j.args->>'generation'=f.generation::text))
        """,
        [now]
      ).rows

    count
  end

  def fetch_crowd(term, ids, opts \\ []) do
    with {:ok, {status, fetch}} when status in [:admitted, :cached, :coalesced] <-
           admit("crowd", term, ids, Keyword.put(opts, :enqueue, false)) do
      case status do
        :admitted ->
          case perform(fetch.id, fetch.generation, opts) do
            {:ok, %{source_record_id: id}} when is_integer(id) ->
              {:ok, Repo.get!(SourceRecord, id)}

            {:error, _} = error ->
              error

            _ ->
              {:error, :no_exact_definition}
          end

        :cached ->
          if fetch.source_record_id &&
               cached_payload?(fetch, Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)),
             do: {:ok, Repo.get!(SourceRecord, fetch.source_record_id)},
             else: {:error, cached_error(fetch.outcome)}

        :coalesced ->
          {:error, :in_flight}
      end
    else
      {:ok, {:deferred, reason}} -> {:error, reason}
      {:error, _} = error -> error
    end
  end

  def perform(id, generation, opts \\ []) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    claimed =
      Repo.transaction(fn ->
        f = Repo.one!(from f in EvidenceFetch, where: f.id == ^id, lock: "FOR UPDATE")

        if f.generation == generation && f.state == "queued" do
          {:run,
           Repo.update!(
             Ecto.Changeset.change(f, state: "running", lease_until: DateTime.add(now, 60))
           )}
        else
          :stale
        end
      end)

    case claimed do
      {:ok, {:run, f}} ->
        claim = fn stage -> claim(f, stage, now) end

        result =
          try do
            case f.kind do
              "crowd" ->
                DevilsDictionary.Sources.CrowdEvidence.retrieve(
                  f.term,
                  f.lexeme_ids,
                  Keyword.put(opts, :claim, claim)
                )

              "identity" ->
                DevilsDictionary.Sources.VisitIdentity.retrieve(f.lexeme_ids, claim)
            end
          rescue
            _ -> {:error, :request_failed}
          end

        finish(f, result, opts)

      _ ->
        {:error, :stale_fetch}
    end
  end

  def claim(f, stage, now) do
    policy =
      Policy.for!(
        Sources.get_source_by_slug!(
          if f.kind == "crowd", do: "urban-dictionary", else: "wikidata"
        ).slug
      )

    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock($1)", [f.source_id])
      current = Repo.get!(EvidenceFetch, f.id)

      if current.generation != f.generation or current.state != "running" or
           not later?(current.lease_until, now),
         do: Repo.rollback(:stale_fetch)

      cutoff = DateTime.add(now, -policy.request_budget_window_seconds)

      [[used]] =
        Repo.query!(
          "SELECT (SELECT count(*) FROM discovery_request_attempts WHERE source_id=$1 AND attempted_at>$2)+(SELECT count(*) FROM evidence_request_attempts WHERE source_id=$1 AND attempted_at>$2)",
          [f.source_id, cutoff]
        ).rows

      source = Repo.get!(DevilsDictionary.Sources.Source, f.source_id)
      if not source.active, do: Repo.rollback(:source_disabled)

      if source.discovery_retry_after && later?(source.discovery_retry_after, now),
        do: Repo.rollback(:budget_exhausted)

      if used >= policy.request_budget_limit, do: Repo.rollback(:budget_exhausted)

      [[latest]] =
        Repo.query!(
          "SELECT max(attempted_at) AT TIME ZONE 'UTC' FROM (SELECT attempted_at FROM discovery_request_attempts WHERE source_id=$1 UNION ALL SELECT attempted_at FROM evidence_request_attempts WHERE source_id=$1) a",
          [f.source_id]
        ).rows

      scheduled =
        if latest,
          do: Enum.max([now, DateTime.add(latest, 1000, :millisecond)], DateTime),
          else: now

      wait = max(DateTime.diff(scheduled, now, :millisecond), 0)
      if wait > 15_000, do: Repo.rollback(:budget_exhausted)

      Repo.insert_all("evidence_request_attempts", [
        %{fetch_id: f.id, source_id: f.source_id, stage: stage, attempted_at: scheduled}
      ])

      wait
    end)
  end

  defp finish(f, result, opts) do
    clock =
      if Keyword.has_key?(opts, :now),
        do: fn -> Keyword.fetch!(opts, :now) end,
        else: &DateTime.utc_now/0

    now = clock.()

    Repo.transaction(fn ->
      current = Repo.one!(from r in EvidenceFetch, where: r.id == ^f.id, lock: "FOR UPDATE")

      if current.state != "running" or current.generation != f.generation or
           not later?(current.lease_until, now),
         do: Repo.rollback(:stale_fetch)

      if not Repo.get!(DevilsDictionary.Sources.Source, f.source_id).active,
        do: Repo.rollback(:source_disabled)

      {state, outcome, record, summary, cooldown} =
        case result do
          {:ok, {:record, source, attrs}} ->
            {:ok, record} = Sources.upsert_record(source, attrs)
            {:ok, expiry, _} = DateTime.from_iso8601(attrs.raw["expires_at"])

            %{revision_id: record.current_revision.id}
            |> DevilsDictionary.Sources.EvidenceExpiryWorker.new(scheduled_at: expiry)
            |> Oban.insert!()

            {"succeeded", "retrieved", record.id, %{}, 86_400}

          {:ok, {:identity, data}} ->
            summary = DevilsDictionary.Sources.VisitIdentity.commit(f.lexeme_ids, data)
            outcome = if summary["links_written"] > 0, do: "linked", else: "nothing_to_link"
            {"succeeded", outcome, nil, summary, 172_800}

          {:error, {:rate_limited, seconds}} ->
            DevilsDictionary.Discovery.Budget.defer_source(
              f.source_id,
              DateTime.add(now, seconds),
              "evidence_rate_limited"
            )

            {"deferred", "deferred_budget", nil, %{"failure_code" => "rate_limited"}, seconds}

          {:error, :budget_exhausted} ->
            {"deferred", "deferred_budget", nil, %{}, 60}

          {:error, :no_exact_definition} ->
            {"empty", "no_exact_definition", nil, %{}, 1800}

          {:error, _} ->
            {"failed", "request_failed", nil, %{}, 60}
        end

      if not later?(current.lease_until, clock.()), do: Repo.rollback(:stale_fetch)

      if not Repo.get!(DevilsDictionary.Sources.Source, f.source_id).active,
        do: Repo.rollback(:source_disabled)

      done =
        Repo.update!(
          Ecto.Changeset.change(current,
            state: state,
            outcome: outcome,
            source_record_id: record,
            summary: summary,
            retry_after: DateTime.add(now, cooldown),
            lease_until: nil
          )
        )

      if f.kind == "identity", do: link_attempts(done, now)
      done
    end)
    |> tap(fn
      {:ok, _} ->
        Phoenix.PubSub.broadcast(
          DevilsDictionary.PubSub,
          "evidence:" <> f.scope_key,
          {:evidence_ready, f.lexeme_ids}
        )

      _ ->
        :ok
    end)
    |> case do
      {:ok, %{state: "succeeded"} = done} ->
        {:ok, done}

      {:ok, %{outcome: "deferred_budget"}} ->
        {:error, :budget_exhausted}

      {:ok, %{outcome: "no_exact_definition"}} ->
        {:error, :no_exact_definition}

      {:ok, _} ->
        {:error, :request_failed}

      {:error, :identity_busy} ->
        defer_identity_busy(f, clock.())

      {:error, _} ->
        {:error, :stale_fetch}
    end
  end

  defp defer_identity_busy(f, now) do
    result =
      Repo.transaction(fn ->
        current = Repo.one!(from r in EvidenceFetch, where: r.id == ^f.id, lock: "FOR UPDATE")

        if current.generation != f.generation or current.state != "running" or
             not later?(current.lease_until, now),
           do: Repo.rollback(:stale_fetch)

        done =
          Repo.update!(
            Ecto.Changeset.change(current,
              state: "deferred",
              outcome: "identity_busy",
              retry_after: DateTime.add(now, 60),
              lease_until: nil,
              summary: %{"failure_code" => "identity_lock_busy"}
            )
          )

        link_attempts(done, now)
      end)

    case result do
      {:ok, _} ->
        Phoenix.PubSub.broadcast(
          DevilsDictionary.PubSub,
          "evidence:" <> f.scope_key,
          {:evidence_ready, f.lexeme_ids}
        )

        {:error, :identity_busy}

      {:error, _} ->
        {:error, :stale_fetch}
    end
  end

  defp link_attempts(f, now) do
    outcome =
      if f.outcome in ["linked", "nothing_to_link", "deferred_budget"],
        do: f.outcome,
        else: "failed"

    rows =
      Enum.map(
        f.lexeme_ids,
        &%{
          lexeme_id: &1,
          attempted_at: now,
          outcome: outcome,
          qids_fetched: f.summary["qids_fetched"] || 0,
          links_written: f.summary["links_written"] || 0,
          retry_after: f.retry_after,
          fetch_id: f.id
        }
      )

    Repo.insert_all("lexeme_link_attempts", rows,
      on_conflict:
        {:replace,
         [:attempted_at, :outcome, :qids_fetched, :links_written, :retry_after, :fetch_id]},
      conflict_target: [:lexeme_id]
    )
  end

  def provision(page) do
    ids = Enum.map(page.headword.lexemes, & &1.id)

    for {kind, slug} <- [{"identity", "wikidata"}, {"crowd", "urban-dictionary"}],
        source = Sources.get_source_by_slug(slug),
        source && source.active do
      admit(kind, page.headword.lemma, ids)
    end

    :ok
  end

  def subscribe(ids) do
    for kind <- ["crowd", "identity"] do
      key = Digest.term(%{ids: Enum.sort(Enum.uniq(ids)), kind: kind})
      Phoenix.PubSub.subscribe(DevilsDictionary.PubSub, "evidence:" <> key)
    end
  end

  def unsubscribe(ids) do
    for kind <- ["crowd", "identity"] do
      key = Digest.term(%{ids: Enum.sort(Enum.uniq(ids)), kind: kind})
      Phoenix.PubSub.unsubscribe(DevilsDictionary.PubSub, "evidence:" <> key)
    end
  end

  def cleanup(opts \\ []) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    limit = Keyword.get(opts, :limit, 100)

    rows =
      Repo.all(
        from r in DevilsDictionary.Corpus.SourceRecordRevision,
          where: fragment("jsonb_exists(?, 'evidence_term')", r.payload),
          where:
            fragment(
              "CASE WHEN pg_input_is_valid(?->>'expires_at','timestamp with time zone') THEN (?->>'expires_at')::timestamptz <= ? ELSE true END",
              r.payload,
              r.payload,
              ^now
            ),
          order_by: fragment("?->>'expires_at'", r.payload),
          limit: ^limit,
          select: %{r | payload: r.payload}
      )

    Enum.count(rows, fn rev ->
      expired =
        case DateTime.from_iso8601(rev.payload["expires_at"] || "") do
          {:ok, expiry, _} -> DateTime.compare(expiry, now) != :gt
          _ -> true
        end

      if expired do
        Repo.transaction(fn ->
          Repo.query!("SELECT id FROM source_records WHERE id=$1 FOR UPDATE", [
            rev.source_record_id
          ])

          Repo.query!("SELECT id FROM source_record_revisions WHERE id=$1 FOR UPDATE", [rev.id])

          Repo.query!(
            "UPDATE source_record_revisions SET payload=$2,revision_key=$3 WHERE id=$1 AND payload ? 'evidence_term'",
            [
              rev.id,
              Map.merge(
                Map.take(
                  rev.payload,
                  ~w(definition_id definition_sha256 meaning_ids published_at observed_at expires_at attribution permitted_use)
                ),
                %{"_evidence_redacted" => true, "content_sha256" => rev.checksum}
              ),
              "redacted-evidence:#{rev.id}:#{rev.checksum}"
            ]
          )
        end)

        true
      else
        false
      end
    end)
  end

  defp cached_error("no_exact_definition"), do: :no_exact_definition
  defp cached_error("deferred_budget"), do: :budget_exhausted
  defp cached_error("identity_busy"), do: :identity_busy
  defp cached_error(_), do: :request_failed

  defp cached_payload?(%{kind: "identity"}, _now), do: true

  defp cached_payload?(%{state: state}, _now) when state in ["empty", "failed", "deferred"],
    do: true

  defp cached_payload?(%{source_record_id: nil}, _now), do: false

  defp cached_payload?(f, now) do
    with %{} = raw <- Sources.raw(f.source_record_id),
         {:ok, expiry, _} <- DateTime.from_iso8601(raw["expires_at"] || "") do
      later?(expiry, now)
    else
      _ -> false
    end
  end

  defp later?(nil, _), do: false
  defp later?(at, now), do: DateTime.compare(at, now) == :gt
end
