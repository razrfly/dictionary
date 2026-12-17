defmodule DevilsDictionary.Curation.EvidenceInventory do
  @moduledoc """
  Read-only layer over Candidates and ShelfCitations; never re-fetches a provider
  or starts discovery. Source payloads stay in existing revision tables.
  """
  import Ecto.Query
  alias DevilsDictionary.Repo
  alias DevilsDictionary.Curation.{Candidates, Evidence, ShelfCitations}
  alias DevilsDictionary.Registry.{ContentRevision, SenseRevision}
  alias DevilsDictionary.Sources.{Source, SourceRecord}
  alias DevilsDictionary.Corpus.SourceRecordRevision

  def for_page(page, opts \\ []) do
    now = Keyword.get(opts, :now, DateTime.utc_now())
    candidates = Candidates.for_page(page, evidence_only: true)
    sources = Repo.all(Source) |> Map.new(&{&1.slug, &1})

    base =
      candidates.highlights
      |> Enum.uniq_by(& &1.key)
      |> Enum.map(&from_candidate(&1, sources, now))

    crowd = crowd_records(page.headword.lemma, candidates.scope.ids, now)
    items = base ++ crowd

    meanings =
      items
      |> Enum.flat_map(&(&1["meaning_ids"] || []))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(fn id -> %{"meaning_id" => id, "label" => meaning_label(id)} end)

    %{
      target: %{"word" => page.headword.lemma, "lexeme_ids" => candidates.scope.ids},
      meanings: meanings,
      items: items,
      provider_statuses: coverage(sources, items, candidates.scope.ids, now)
    }
  end

  @doc "Project installed dictionary revisions without consulting the retrieval ledger."
  def corpus(candidates, now) do
    sources = Repo.all(Source) |> Map.new(&{&1.slug, &1})

    candidates.highlights
    |> Enum.filter(
      &(&1.kind in [:content, :sense_definition, :sense_quotation] and
          &1.source.slug in ~w(bierce johnson wordnet wiktionary))
    )
    |> Enum.uniq_by(& &1.key)
    |> Enum.flat_map(fn candidate ->
      item = from_candidate(candidate, sources, now)
      [item | examples(candidate, item)]
    end)
  end

  defp examples(%{kind: :sense_definition, spec: spec}, %{"source" => "wiktionary"} = item) do
    rev = Repo.get!(SenseRevision, spec.sense_revision_id)

    for {%{"type" => "example", "text" => text}, index} <- Enum.with_index(rev.examples || []),
        is_binary(text) and text != "" do
      attrs =
        Map.merge(item, %{"candidate_id" => "example-#{rev.id}-#{index}", "kind" => "example"})

      Evidence.project(attrs, %{"examples" => rev.examples}, [["examples", index, "text"]])
    end
  end

  defp examples(_, _), do: []

  defp from_candidate(c, sources, now) do
    candidate_source = c.source || %{slug: "registry"}
    source = sources[candidate_source.slug]
    meaning = meaning((c.spec || %{})[:meaning])

    attrs = %{
      "candidate_id" => c.key,
      "source" => candidate_source.slug,
      "kind" => kind(c.kind),
      "meaning_ids" => List.wrap(meaning),
      "label" => c[:title] || c[:label],
      "status" => status(c.status),
      "published_at" => nil,
      "observed_at" => DateTime.to_iso8601(now),
      "expires_at" => nil,
      "source_url" => source && source.homepage,
      "attribution" => source && (source.attribution || source.name),
      "permitted_use" => rights(source)
    }

    {attrs, payload, paths} = payload(c, attrs)
    Evidence.project(attrs, payload, paths)
  end

  defp payload(%{kind: :sense_definition, spec: spec}, attrs) do
    rev = Repo.get!(SenseRevision, spec.sense_revision_id)

    {Map.merge(attrs, %{
       "revision" => %{"table" => "sense_revisions", "id" => rev.id},
       "observed_at" => DateTime.to_iso8601(rev.inserted_at),
       "source_url" => rev.url || attrs["source_url"]
     }), %{"gloss" => rev.gloss}, [["gloss"]]}
  end

  defp payload(%{kind: :sense_quotation, spec: spec}, attrs) do
    rev = Repo.get!(SenseRevision, spec.sense_revision_id)
    "quotation:" <> index = spec.locator
    index = String.to_integer(index)
    example = Enum.at(rev.examples, index) || %{}

    attrs =
      Map.merge(attrs, %{
        "revision" => %{"table" => "sense_revisions", "id" => rev.id},
        "observed_at" => DateTime.to_iso8601(rev.inserted_at),
        "source_url" => example["url"] || rev.url || attrs["source_url"],
        "attribution" => example["ref"] || example["author"] || attrs["attribution"]
      })

    {attrs, %{"examples" => rev.examples}, [["examples", index, "text"]]}
  end

  defp payload(%{kind: :content, spec: spec}, attrs) do
    rev = Repo.get!(ContentRevision, spec.content_revision_id)

    {Map.merge(attrs, %{
       "revision" => %{"table" => "content_revisions", "id" => rev.id},
       "source_url" => rev.canonical_url,
       "publication_year" => rev.year,
       "observed_at" => DateTime.to_iso8601(rev.inserted_at)
     }), %{"body" => rev.body}, [["body"]]}
  end

  defp payload(%{kind: :shelf, spec: spec}, attrs) do
    alias DevilsDictionary.Discovery.{Result, Run}

    o =
      ShelfCitations.observation(
        Repo.get!(Result, spec.shelf.result),
        Repo.get!(Run, spec.shelf.run)
      )

    data = o.payload || %{}
    preview = data["preview_metadata"] || %{}

    fields =
      case attrs["source"] do
        "guardian" -> [["match_details", "lines", 0, "text"], ["preview_metadata", "description"]]
        "commons" -> [["preview_metadata", "description"]]
        "met" -> [["preview_metadata", "description"]]
        "poetrydb" -> [["match_details", "lines", 0, "text"]]
        _ -> []
      end

    use = attrs["permitted_use"]

    use =
      if attrs["source"] == "commons" do
        license = preview["license"] || ""

        approved =
          license in ["Public domain", "CC0"] or String.starts_with?(license, "CC BY ") or
            String.starts_with?(license, "CC BY-SA ")

        Map.merge(use, %{
          "model_input" => approved,
          "license" => "CC BY-SA 4.0 (description text)",
          "license_url" => "https://creativecommons.org/licenses/by-sa/4.0/",
          "media_license" => license,
          "media_license_url" => preview["license_url"],
          "text_attribution" => "Wikimedia Commons contributors; file description/history",
          "policy_url" =>
            "https://commons.wikimedia.org/wiki/Commons:Licensing#Text_(structured_data,_descriptions,_etc.)"
        })
      else
        use
      end

    attrs =
      Map.merge(attrs, %{
        "permitted_use" => use,
        "revision" => %{"table" => "source_record_revisions", "id" => o.revision && o.revision.id},
        "observation_id" => o.result.id,
        "run_id" => o.run.id,
        "source_url" => preview["source_url"],
        "published_at" => preview["published_at"],
        "observed_at" => DateTime.to_iso8601(o.observed_at),
        "expires_at" => DateTime.to_iso8601(o.expires_at),
        "status" => status(o.status),
        "attribution" =>
          Enum.join(
            Enum.filter(
              [preview["author"], preview["creator"], preview["attribution"]],
              &is_binary/1
            ),
            " · "
          ),
        "kind" =>
          if(o.kind == "news",
            do: "news",
            else: if(o.kind == "poems", do: "quotation", else: "visual")
          )
      })

    {attrs, data, fields}
  end

  defp payload(_c, attrs),
    do: {Map.put(attrs, "revision", %{}), %{}, []}

  defp crowd_records(term, ids, now) do
    rows =
      Repo.all(
        from r in SourceRecord,
          join: s in Source,
          on: s.id == r.source_id,
          join: v in SourceRecordRevision,
          on: v.source_record_id == r.id and v.revision_key == r.content_hash,
          where: s.slug == "urban-dictionary" and s.active and r.display_allowed,
          where: fragment("?->>'evidence_term' = ?", v.payload, ^term),
          select: {r, %{v | payload: v.payload}, s}
      )

    for {rec, rev, source} <- rows do
      raw = rev.payload
      allowed = Enum.map(ids, &"lexeme:#{&1}")

      attrs = %{
        "candidate_id" => "crowd:#{rec.id}",
        "source" => source.slug,
        "kind" => "definition",
        "meaning_ids" => raw["meaning_ids"] || [],
        "revision" => %{"table" => "source_record_revisions", "id" => rev.id},
        "source_url" => rec.url,
        "published_at" => raw["published_at"],
        "observed_at" => raw["observed_at"],
        "expires_at" => raw["expires_at"],
        "attribution" => raw["attribution"],
        "permitted_use" => raw["permitted_use"],
        "status" =>
          if(Enum.all?(raw["meaning_ids"] || [], &(&1 in allowed)), do: "ok", else: "wrong_sense")
      }

      # now is evaluated by the same status function used by packet/display.
      _ = now
      Evidence.project(attrs, raw, [["evidence"]])
    end
  end

  defp rights(nil), do: %{}

  defp rights(source) do
    corpus = source.slug in ~w(bierce johnson wordnet wiktionary wikipedia)

    %{
      "display" => source.active,
      "model_input" =>
        corpus or source.slug == "guardian" or source.config["evidence_model_input"] == true,
      "use_basis" =>
        if(source.slug == "guardian",
          do: "owner_directed_bounded_feed_excerpt",
          else: "source_policy"
        ),
      "license" => source.license,
      "license_url" => source.license_url,
      "retention" => if(corpus, do: "corpus_revision", else: "existing_provider_policy")
    }
  end

  defp meaning({:lexeme, id}), do: "lexeme:#{id}"
  defp meaning({:sense_revision, id}), do: "sense_revision:#{id}"
  defp meaning(_), do: nil

  defp meaning_label("sense_revision:" <> id) do
    case Repo.get(SenseRevision, String.to_integer(id)) do
      nil -> "Unavailable meaning"
      rev -> rev.gloss
    end
  end

  defp meaning_label("lexeme:" <> id) do
    case Repo.get(DevilsDictionary.Registry.Lexeme, String.to_integer(id)) do
      nil -> "Unavailable word"
      lexeme -> lexeme.lemma
    end
  end

  defp status({:error, reason}), do: status(reason)
  defp status(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp status(reason) when is_binary(reason), do: reason
  defp status(_), do: "unavailable"
  defp kind(:sense_quotation), do: "quotation"
  defp kind(k) when k in [:content, :sense_definition], do: "definition"
  defp kind(_), do: "visual"

  defp coverage(sources, items, ids, now) do
    fetches =
      Repo.all(
        from f in DevilsDictionary.Sources.EvidenceFetch,
          where: f.lexeme_ids == ^Enum.sort(ids),
          select: {f.source_id, f}
      )
      |> Map.new()

    runs =
      Repo.all(
        from r in DevilsDictionary.Discovery.Run,
          join: m in DevilsDictionary.Discovery.Mapping,
          on: m.id == r.mapping_id,
          where: m.target_object_id in ^ids and m.enabled,
          distinct: m.source_id,
          order_by: [asc: m.source_id, desc: r.id],
          select: {m.source_id, r}
      )
      |> Map.new()

    slugs =
      ~w(bierce johnson wordnet wiktionary wikipedia wikidata urban-dictionary artsy) ++
        Enum.map(DevilsDictionary.Discovery.Providers.all(), & &1.slug())

    for slug <- Enum.uniq(slugs) do
      source = sources[slug]

      held = source && (fetches[source.id] || runs[source.id])
      own = Enum.filter(items, &(&1["source"] == slug))
      states = Enum.map(own, &Evidence.status(&1, &1["meaning_ids"], now))

      %{
        "source" => slug,
        "reason" => held && (Map.get(held, :outcome) || Map.get(held, :error_code)),
        "retry_after" => held && iso(Map.get(held, :retry_after) || Map.get(held, :retry_at)),
        "status" =>
          cond do
            is_nil(source) ->
              "not_installed"

            not source.active ->
              "disabled"

            slug == "artsy" ->
              "metadata_only_not_projected"

            held &&
                Map.get(held, :state, Map.get(held, :status)) in ["failed", "deferred", :failed] ->
              status(Map.get(held, :state, Map.get(held, :status)))

            own != [] and Enum.all?(states, &(&1 == "expired")) ->
              "expired"

            held && Map.get(held, :state) in ["queued", "running"] ->
              held.state

            slug == "wikidata" ->
              "identity_metadata_not_projected"

            Enum.any?(items, &(&1["source"] == slug)) ->
              "loaded"

            held && Map.get(held, :state) == "empty" ->
              "empty"

            held && Map.get(held, :status) == :succeeded ->
              "no_substantive_evidence"

            true ->
              "not_loaded"
          end
      }
    end
  end

  defp iso(nil), do: nil
  defp iso(%DateTime{} = at), do: DateTime.to_iso8601(at)
end
