defmodule DevilsDictionary.Sources.VisitIdentity do
  @moduledoc "Identifier-only on-visit resolution; at most five source-published absent QIDs, no parent walk."
  alias DevilsDictionary.{Repo, Sources}
  alias DevilsDictionary.Absorb.{Linker, Materializer}
  alias DevilsDictionary.Absorb.Clients.Wikidata, as: Client
  alias DevilsDictionary.Absorb.Sources.Wikidata
  alias DevilsDictionary.Sources.SourceRecord

  def missing(ids) do
    Repo.query!(
      """
        SELECT DISTINCT q.qid FROM senses s
        JOIN sources src ON src.id=s.source_id AND src.slug IN ('wordnet','wiktionary') AND src.active
        JOIN sense_revisions r ON r.sense_id=s.object_id AND r.is_current AND r.lifecycle_state='active'
        CROSS JOIN LATERAL jsonb_array_elements_text(
          CASE jsonb_typeof(r.metadata->'wikidata')
            WHEN 'array' THEN r.metadata->'wikidata'
            WHEN 'string' THEN jsonb_build_array(r.metadata->'wikidata')
            ELSE '[]'::jsonb END) q(qid)
        WHERE s.lexeme_id=ANY($1) AND s.identity_state='active'
          AND q.qid ~ '^Q[1-9][0-9]*$'
          AND NOT EXISTS(SELECT 1 FROM external_identifiers x WHERE x.namespace='wikidata' AND x.external_id=q.qid AND x.status='verified')
        ORDER BY q.qid LIMIT 5
      """,
      [ids],
      log: false
    ).rows
    |> List.flatten()
  end

  def retrieve(ids, claim) do
    qids = missing(ids)

    if qids == [] do
      {:ok, {:identity, %{qids: [], entities: %{}}}}
    else
      with {:ok, wait} <- claim.("wikidata:visit_identity"),
           :ok <- wait(wait),
           {:ok, entities} <- Client.fetch(qids, rate_limit_ms: 0, retry: false, max_retries: 0) do
        valid = Map.new(Enum.filter(entities, fn {qid, e} -> qid in qids and e["id"] == qid end))
        {:ok, {:identity, %{qids: qids, entities: valid}}}
      else
        {:error, {:rate_limited, seconds}} -> {:error, {:rate_limited, seconds}}
        {:error, :budget_exhausted} -> {:error, :budget_exhausted}
        _ -> {:error, :request_failed}
      end
    end
  end

  def commit(ids, %{qids: qids, entities: entities}) do
    before = link_count(ids)
    source = Sources.get_source_by_slug!("wikidata")

    for {qid, raw} <- entities do
      {:ok, record} =
        Sources.upsert_record(source, %{
          external_id: qid,
          url: "https://www.wikidata.org/wiki/" <> qid,
          raw: Wikidata.trim(raw),
          content_hash: SourceRecord.content_hash(raw)
        })

      {:ok, _} = Materializer.run(%{record | raw: Sources.raw(record)}, Wikidata)
    end

    stats = Linker.run_selected(%{lexeme_ids: ids})

    %{
      "qids_requested" => qids,
      "qids_fetched" => map_size(entities),
      "missing_or_redirected" => qids -- Map.keys(entities),
      "links_written" => max(link_count(ids) - before, 0),
      "rungs" => Jason.decode!(Jason.encode!(stats.rungs))
    }
  end

  defp link_count(ids) do
    [[n]] =
      Repo.query!(
        """
          SELECT count(*) FROM assertion_revisions r JOIN predicates p ON p.id=r.predicate_id
          JOIN senses s ON s.object_id=r.subject_object_id
          WHERE s.lexeme_id=ANY($1) AND r.is_current AND r.lifecycle_state='active' AND p.key='refers_to'
        """,
        [ids],
        log: false
      ).rows

    n
  end

  defp wait(n) do
    if n > 0, do: Process.sleep(n)
    :ok
  end
end
