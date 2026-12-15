alias DevilsDictionary.{Repo, Registry, Sources, Lexicon, Discovery}
alias DevilsDictionary.Lexicon.WordPage
alias DevilsDictionary.Curation.{Candidates, Evidence, EvidenceSelection}
alias DevilsDictionary.Curation.Runtime.{ContextChecks, ModelConfig}

unless Mix.env() == :test and System.get_env("MIX_TEST_PARTITION") not in [nil, ""],
  do: raise("private test partition required")

Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
Logger.configure(level: :error)
Application.put_env(:devils_dictionary, :req_options, [])
Application.put_env(:devils_dictionary, :discovery_req_options, [])

Application.put_env(
  :devils_dictionary,
  :user_agent,
  "WordhoardPhase2/1.0 (https://github.com/razrfly/dictionary)"
)

main = System.fetch_env!("DD_ACCEPTANCE_INSTALLATION")

values =
  File.read!(Path.join(main, ".env"))
  |> String.split("\n")
  |> Enum.reduce(%{}, fn line, acc ->
    case String.split(String.trim(line), "=", parts: 2) do
      ["GUARDIAN_API_KEY", v] ->
        Map.put(acc, "guardian", String.trim(v) |> String.trim("\"") |> String.trim("'"))

      _ ->
        acc
    end
  end)

if key = values["guardian"],
  do:
    Application.put_env(
      :devils_dictionary,
      :guardian,
      Keyword.put(Application.get_env(:devils_dictionary, :guardian, []), :api_key, key)
    )

for {key, endpoint} <- [
      {:guardian, "https://content.guardianapis.com/search"},
      {:commons, "https://commons.wikimedia.org/w/api.php"}
    ] do
  config =
    Application.get_env(:devils_dictionary, key, [])
    |> Keyword.delete(:now)
    |> Keyword.put(:endpoint, endpoint)
    |> Keyword.put(:request_interval_ms, 1000)

  Application.put_env(:devils_dictionary, key, config)
end

unless Repo.config()[:port] == 5434, do: raise("dictionary private endpoint required")
source_db = System.fetch_env!("DD_SOURCE_DATABASE")
expected_cluster = System.fetch_env!("DD_EXPECTED_CLUSTER")

{:ok, conn} =
  Postgrex.start_link(
    Keyword.take(Repo.config(), [:hostname, :port, :username, :password]) ++
      [
        database: source_db,
        parameters: [default_transaction_read_only: "on", statement_timeout: "15000"]
      ]
  )

[[dbname, cluster]] =
  Postgrex.query!(
    conn,
    "SELECT current_database(),system_identifier::text FROM pg_control_system()",
    []
  ).rows

unless dbname == source_db and cluster == expected_cluster, do: raise("working identity mismatch")

unless Repo.config()[:database] ==
         "devils_dictionary_test" <> System.fetch_env!("MIX_TEST_PARTITION") and
         Repo.config()[:database] != source_db,
       do: raise("acceptance identity mismatch")

cohort =
  ~w(nepotism greed war love coward patience justice truth hope bestiality corruption scandal)

new = ~w(bank solitude)

[[target_name, target_cluster]] =
  Repo.query!("SELECT current_database(),system_identifier::text FROM pg_control_system()", []).rows

unless target_name == Repo.config()[:database] and target_cluster == expected_cluster,
  do: raise("acceptance endpoint identity mismatch")

ctx = DevilsDictionary.Fixtures.seed_catalog!()

rows =
  Postgrex.query!(
    conn,
    """
    SELECT l.lemma,l.part_of_speech,l.object_id,src.slug,s.object_id,r.id,r.gloss,r.examples,r.metadata,r.url,r.group_key,r.position,r.source_record_revision_id
    FROM lexemes l JOIN senses s ON s.lexeme_id=l.object_id
    JOIN sense_revisions r ON r.sense_id=s.object_id AND r.is_current AND r.lifecycle_state='active'
    JOIN sources src ON src.id=s.source_id
    WHERE l.lemma=ANY($1) AND l.language_tag='en' AND l.part_of_speech='noun'
    AND src.slug IN ('wordnet','wiktionary')
    ORDER BY l.lemma,src.slug,r.position,r.id
    """,
    [cohort ++ new]
  ).rows

lexemes =
  rows
  |> Enum.group_by(&hd/1)
  |> Enum.map(fn {word, senses} ->
    if held = Repo.get_by(DevilsDictionary.Registry.Lexeme, lemma: word, part_of_speech: "noun") do
      {word, held}
    else
      {:ok, lex} =
        Registry.create_lexeme(%{
          lemma: word,
          slug: word,
          language_tag: "en",
          part_of_speech: "noun",
          source_ids: Enum.map(["wordnet", "wiktionary"], &ctx.sources[&1].id),
          enriched_at: DateTime.utc_now()
        })

      # Exact installation source revisions, not synthetic definitions.
      for row <- senses do
        [
          _,
          _,
          oldlex,
          slug,
          oldsense,
          oldrev,
          gloss,
          examples,
          metadata,
          url,
          group,
          pos,
          source_rev
        ] = row

        raw = %{
          "installed_lexeme_id" => oldlex,
          "installed_sense_id" => oldsense,
          "installed_sense_revision_id" => oldrev,
          "installed_source_revision_id" => source_rev,
          "gloss" => gloss,
          "examples" => examples,
          "metadata" => metadata,
          "source_url" => url
        }

        {:ok, record} =
          Sources.upsert_record(ctx.sources[slug], %{
            external_id: "phase2-installed-sense:#{oldrev}",
            raw: raw,
            content_hash: Sources.SourceRecord.content_hash(raw),
            url: url
          })

        {:ok, _} =
          Registry.create_sense(%{
            lexeme_id: lex.object_id,
            source_id: ctx.sources[slug].id,
            external_key: "phase2:#{oldrev}",
            gloss: gloss,
            examples: examples,
            metadata: metadata,
            url: url,
            group_key: group,
            position: pos,
            source_record_revision_id: record.current_revision.id
          })
      end

      {word, lex}
    end
  end)
  |> Map.new()

pins = File.read!(System.fetch_env!("DD_CONTEXT_ASSETS") <> "/manifest.json") |> Jason.decode!()

[
  [
    baseline_name,
    baseline_manifest,
    baseline_weights,
    baseline_runtime,
    baseline_template,
    generation
  ]
] =
  Postgrex.query!(
    conn,
    "SELECT model_name,manifest_digest,weights_digest,runtime_version,template_digest,generation FROM local_model_configs WHERE id=1",
    []
  ).rows

baseline = pins["models"]["qwen3.5:9b"]
strip = fn value -> String.replace_prefix(value, "sha256:", "") end

unless baseline_name == "qwen3.5:9b" and strip.(baseline_manifest) == baseline["manifest_sha256"] and
         strip.(baseline_weights) == baseline["weights_sha256"] and
         baseline_runtime == baseline["runtime_version"] and
         strip.(baseline_template) == baseline["runtime_template_sha256"],
       do: raise("baseline pin mismatch")

configs =
  for name <- ["qwen3.5:9b", "qwen3.5:4b"] do
    p = pins["models"][name]

    %ModelConfig{
      model_name: name,
      manifest_digest: p["manifest_sha256"],
      weights_digest: p["weights_sha256"],
      template_digest: p["runtime_template_sha256"],
      runtime_version: p["runtime_version"],
      generation: generation
    }
  end

File.write!(
  System.fetch_env!("DD_LIVE_RECEIPT") <> ".progress",
  Jason.encode!(%{stage: "corpus_loaded", words: Map.keys(lexemes), source_senses: length(rows)})
)

out =
  for word <- cohort ++ new do
    lex = Map.fetch!(lexemes, word)
    ids = [lex.object_id]
    {:ok, {status, f}} = Sources.EvidenceLifecycle.admit("identity", word, ids, enqueue: false)

    identity =
      if status == :admitted,
        do: Sources.EvidenceLifecycle.perform(f.id, f.generation),
        else: {:ok, f}

    crowd = Sources.CrowdEvidence.fetch(word, ids)
    # Only the predeclared coherent example queries the current external shelves.
    providers =
      if word == "war" do
        target = %{
          object_id: lex.object_id,
          lexeme_ids: ids,
          term: word,
          language: "en",
          relevance: "term"
        }

        for slug <- ["guardian", "commons"] do
          admitted = Discovery.request(target, slug)

          executed =
            case admitted do
              {status, %DevilsDictionary.Discovery.Run{id: id}}
              when status in [:queued, :in_flight, :cached] ->
                Discovery.execute_run(id)

              {:ok, %{id: id}} ->
                Discovery.execute_run(id)

              {:ok, {_, %{id: id}}} ->
                Discovery.execute_run(id)

              _ ->
                :not_executed
            end

          %{source: slug, admission: inspect(admitted, limit: 3), execution: inspect(executed)}
        end
      else
        []
      end

    page = word |> Lexicon.lookup() |> WordPage.build(viewer: :public)
    now = DateTime.utc_now()
    inv = Candidates.evidence_for_page(page, now: now)

    opts = [
      now: now,
      format: EvidenceSelection.schema(),
      python: System.fetch_env!("DD_CONTEXT_PYTHON"),
      assets: System.fetch_env!("DD_CONTEXT_ASSETS")
    ]

    measured = ContextChecks.prepare(inv, configs, opts)

    packet =
      case measured do
        {:ok, frozen} ->
          %{
            hash: frozen.hash,
            manifest: frozen.manifest,
            context: frozen.context_receipt,
            categories: Enum.frequencies_by(frozen.packet["candidates"], & &1["kind"]),
            sources: Enum.frequencies_by(frozen.packet["candidates"], & &1["source"])
          }

        {:error, why} ->
          %{error: inspect(why)}
      end

    record = %{
      word: word,
      development_example: word in new,
      identity:
        case identity do
          {:ok, result} -> result.summary
          {:error, why} -> %{error: inspect(why)}
        end,
      crowd:
        case crowd do
          {:ok, _} -> "retrieved"
          {:error, why} -> inspect(why)
        end,
      providers: providers,
      inventory_categories: Enum.frequencies_by(inv.items, & &1["kind"]),
      inventory_statuses:
        Enum.frequencies_by(
          inv.items,
          &Evidence.status(&1, Enum.map(inv.meanings, fn m -> m["meaning_id"] end), now)
        ),
      packet: packet
    }

    IO.puts(
      Jason.encode!(%{
        word: word,
        identity: record.identity,
        crowd: record.crowd,
        providers: providers,
        packet: Map.take(packet, [:error, :categories, :sources])
      })
    )

    record
  end

File.write!(
  System.fetch_env!("DD_LIVE_RECEIPT"),
  Jason.encode!(
    %{
      version: "phase2-live-acceptance-v1",
      at: DateTime.to_iso8601(DateTime.utc_now()),
      cohort: cohort,
      new_development_words: new,
      source_senses: length(rows),
      results: out
    },
    pretty: true
  )
)
