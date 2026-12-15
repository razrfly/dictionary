defmodule DevilsDictionary.Examples.TypedNominees do
  @moduledoc "Bounded, source-typed event/work/artifact nominees; never name matching or a creator fallback."
  alias DevilsDictionary.{Repo, Registry, Sources}
  alias DevilsDictionary.Absorb.Clients.Wikidata, as: Client
  alias DevilsDictionary.Absorb.Sources.Wikidata
  import Ecto.Query
  alias DevilsDictionary.Registry.{Entity, ExternalIdentifier}
  alias DevilsDictionary.Corpus.SourceRecordRevision

  def prepare([], _claim), do: %{}

  def prepare(qids, claim) do
    qids = qids |> Enum.uniq() |> Enum.take(50)

    with true <- is_function(claim, 1),
         {:ok, wait} <- claim.("wikidata:typed_nominees") do
      if wait > 0, do: Process.sleep(wait)

      case Client.fetch(qids, rate_limit_ms: 0, retry: false, max_retries: 0) do
        {:ok, entities} -> Map.new(qids, fn qid -> {qid, classify(qid, entities[qid])} end)
        {:error, _} -> Map.new(qids, &{&1, {:transient, :request_failed}})
      end
    else
      _ -> Map.new(qids, &{&1, {:transient, :budget_exhausted}})
    end
  end

  def classify(qid, %{"id" => qid} = raw) do
    kind = Wikidata.kind_from_classes(Client.entity_ids(raw, "P31"))

    if kind in [:event, :work, :artifact],
      do: {:ok, %{kind: kind, raw: raw}},
      else: {:permanent, :unsupported_nominee_kind}
  end

  def classify(_, _), do: {:permanent, :missing_or_redirected}

  def retype_kind(%Entity{entity_kind: :concept, metadata: metadata} = entity, wanted)
      when wanted in ["event", "work", "artifact"] do
    kind = Wikidata.kind_from_classes(metadata["wikidata_instance_of"] || [])

    if Atom.to_string(kind) == wanted and not is_nil(verified_classification(entity, kind)),
      do: {:ok, kind},
      else: :error
  end

  def retype_kind(_, _), do: :error

  defp verified_classification(entity, kind) do
    rows =
      Repo.all(
        from x in ExternalIdentifier,
          join: r in SourceRecordRevision,
          on: r.id == x.source_record_revision_id,
          where:
            x.object_id == ^entity.object_id and x.namespace == "wikidata" and
              x.status == :verified,
          select: {x.external_id, r.id, r.payload}
      )

    Enum.find_value(rows, fn {qid, revision_id, raw} ->
      if raw["id"] == qid and Wikidata.kind_from_classes(Client.entity_ids(raw, "P31")) == kind,
        do: %{"wikidata_qid" => qid, "source_record_revision_id" => revision_id}
    end)
  end

  def mint!(qid, attrs, wanted) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1,0))", ["wikidata:" <> qid])

    case Registry.by_external_id("wikidata", qid) do
      nil ->
        do_mint!(qid, attrs, wanted)

      id ->
        entity = Repo.get!(Entity, Registry.canonical_id(id))

        if Atom.to_string(entity.entity_kind) == wanted,
          do: {entity.object_id, false},
          else: Repo.rollback({:unresolved, :subject_kind_mismatch})
    end
  end

  defp do_mint!(qid, %{kind: kind, raw: raw}, wanted) do
    if Atom.to_string(kind) != wanted, do: Repo.rollback({:unresolved, :subject_kind_mismatch})
    source = Sources.get_source_by_slug!("wikidata")

    {:ok, record} =
      Sources.upsert_record(source, %{
        external_id: qid,
        url: "https://www.wikidata.org/wiki/" <> qid,
        raw: Wikidata.trim(raw),
        content_hash: DevilsDictionary.Sources.SourceRecord.content_hash(raw)
      })

    attrs = %{
      entity_kind: kind,
      preferred_label: get_in(raw, ["labels", "en", "value"]) || qid,
      description: get_in(raw, ["descriptions", "en", "value"]),
      metadata: %{
        "minted_by" => "exemplar_manifest",
        "wikidata_instance_of" => Client.entity_ids(raw, "P31"),
        "classification_policy" => "wikidata-kind-v2",
        "source_record_revision_id" => record.current_revision.id
      }
    }

    {:ok, entity} = Registry.create_entity(attrs)

    {:ok, _} =
      Registry.add_external_id(entity.object_id, "wikidata", qid, %{
        status: :verified,
        source_record_revision_id: record.current_revision.id,
        metadata: %{"identity_evidence" => "source_typed_nominee"}
      })

    {entity.object_id, true}
  end

  def retype!(id, wanted, manifest) do
    import Ecto.Query
    entity = Repo.one!(from e in Entity, where: e.object_id == ^id, lock: "FOR UPDATE")

    case retype_kind(entity, wanted) do
      {:ok, kind} ->
        event =
          Map.merge(verified_classification(entity, kind), %{
            "from" => "concept",
            "to" => wanted,
            "policy" => "wikidata-kind-v2",
            "manifest" => manifest,
            "classes" => entity.metadata["wikidata_instance_of"],
            "at" => DateTime.to_iso8601(DateTime.utc_now())
          })

        metadata =
          Map.update(entity.metadata, "classification_history", [event], &(&1 ++ [event]))

        Repo.update!(Entity.changeset(entity, %{entity_kind: kind, metadata: metadata}))
        {id, false}

      :error ->
        if Atom.to_string(entity.entity_kind) == wanted,
          do: {id, false},
          else: Repo.rollback({:unresolved, :classification_changed})
    end
  end
end
