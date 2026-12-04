# Run with MIX_ENV=test and a dedicated MIX_TEST_PARTITION=p4rv2live.
# Operational output directory and prior-day-budget receipt are supplied externally.
require Ecto.Query
alias DevilsDictionary.Repo
alias DevilsDictionary.Curation.{Profiles, Configurations, SeatBinding, Digest}
alias DevilsDictionary.Curation.Agents.PanelDossiers

alias DevilsDictionary.Curation.Runtime.{
  Compare,
  Provenance,
  ServiceProcess,
  Ollama,
  Gateway,
  Service,
  EvaluationRecords,
  EvaluationCohorts,
  EvidenceReview,
  RepairEvidence
}

alias DevilsDictionary.Sources.{Source, Actor}
Logger.configure(level: :warning)
Application.ensure_all_started([:ecto_sql, :req])
{:ok, _} = Repo.start_link(pool_size: 3)
Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)

unless Repo.config()[:database] == "devils_dictionary_testp4rv2live",
  do: raise("wrong private database")

Application.delete_env(:devils_dictionary, :curation_runtime)
Application.delete_env(:devils_dictionary, :curation_runtime_req_options)
out = System.fetch_env!("DD_EXPERIMENT_OUTPUT")
File.mkdir_p!(out)

write = fn name, data ->
  File.write!(Path.join(out, name <> ".json"), Jason.encode!(data, pretty: true))
end

prior = System.fetch_env!("DD_PRIOR_BUDGET_RECEIPT") |> File.read!() |> Jason.decode!()

unless prior["day"] == Date.to_iso8601(Date.utc_today()) and
         prior["total_charged_ms"] + 2 * 125_000 <= 1_800_000,
       do: raise("insufficient aggregate daily budget")

{:ok, conn} =
  Postgrex.start_link(
    hostname: "127.0.0.1",
    port: 5434,
    username: "postgres",
    database: "devils_dictionary_v2",
    parameters: [default_transaction_read_only: "on"]
  )

[["7693849764459364596"]] =
  Postgrex.query!(conn, "SELECT system_identifier::text FROM pg_control_system()", []).rows

[[0]] =
  Postgrex.query!(
    conn,
    "SELECT count(*) FROM inference_attempts WHERE state IN ('admitted','dispatched','uncertain')",
    []
  ).rows

[[0]] =
  Postgrex.query!(
    conn,
    "SELECT count(*) FROM curation_configurations WHERE editor_enabled_version_id IS NOT NULL",
    []
  ).rows

[["paused", nil]] =
  Postgrex.query!(
    conn,
    "SELECT state,holder_attempt_id FROM inference_services WHERE key='studio-ollama'",
    []
  ).rows

[[0]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows

{:ok, review_supervisor} =
  Supervisor.start_link([{EvidenceReview, ttl_ms: 1_800_000}], strategy: :one_for_one)

[{_, review, _, _}] = Supervisor.which_children(review_supervisor)
reviewer = DevilsDictionary.CurationFixtures.account([:reviewer])
author = DevilsDictionary.CurationFixtures.account([:contributor])
operator = DevilsDictionary.CurationFixtures.actor!(reviewer)
%{profiles: profiles} = Configurations.seed!()

opts = [
  run_dir: Path.join(out, "runtime"),
  service_key: "p4-repair-v2",
  daily_budget_ms: 1_800_000 - prior["total_charged_ms"]
]

File.mkdir_p!(opts[:run_dir])
{:ok, %{free_percent: free}} = DevilsDictionary.Curation.Runtime.System.memory()
if free < 40, do: raise("quiet window not established")
{:ok, _} = ServiceProcess.start(opts)

try do
  online =
    Enum.reduce_while(1..60, false, fn _, _ ->
      case Ollama.version(opts) do
        {:ok, _} ->
          {:halt, true}

        _ ->
          Process.sleep(250)
          {:cont, false}
      end
    end)

  unless online, do: raise("listener not ready")

  context = [
    python: "/Volumes/LLM Models/dictionary/private/phase2-tokenizer-venv/bin/python",
    assets: "/Volumes/LLM Models/dictionary/private/context-tokenizers/verified"
  ]

  cases = RepairEvidence.cases()

  prior_words =
    ~w(nepotism greed war love coward patience justice truth hope bestiality corruption scandal bank solitude)

  all_words = Enum.uniq(prior_words ++ Enum.map(cases, & &1["word"]))

  {:ok, registry} =
    EvaluationCohorts.declare(
      %{development: all_words, qualification_holdout: [], panel_holdout: []},
      prior_words
    )

  {head, 0} = System.cmd("git", ["rev-parse", "HEAD"])
  {"", 0} = System.cmd("git", ["status", "--porcelain"])

  machine =
    File.read!("/Volumes/LLM Models/dictionary/private/phase3-machine-quiet.json")
    |> Jason.decode!()

  groups =
    for {spec, case_index} <- Enum.with_index(cases) do
      persona = spec["persona"]
      word = spec["word"]
      {:ok, dossier} = PanelDossiers.fetch(persona)
      profile = Enum.find(profiles, &(&1.slug == persona))
      body = DevilsDictionary.Curation.Agents.Persona.body(dossier)

      pv =
        case Profiles.add_version(
               author,
               profile.id,
               Map.merge(
                 Map.new(body, fn {k, v} -> {String.to_existing_atom(k), v} end),
                 %{reason: "Bounded source-faithful development v2; inactive"}
               )
             ) do
          {:ok, version} ->
            version

          {:error, {:duplicate_version, id}} ->
            Repo.get!(DevilsDictionary.Curation.ProfileVersion, id)
        end

      arms =
        for {label, contract} <- [
              {"current", "evidence-selection-v10"},
              {"repaired", "evidence-selection-v11"}
            ] do
          {:ok, config} =
            Provenance.register(
              "qwen3.5:9b",
              "p4rv2-#{word}-#{label}",
              operator.id,
              Keyword.merge(opts,
                instruction_version: dossier["template_version"],
                output_contract_version: contract,
                generation: %{
                  "num_ctx" => 8192,
                  "num_predict" => 1024,
                  "temperature" => 0,
                  "seed" => 195,
                  "think" => false,
                  "keep_alive" => "10m"
                }
              )
            )

          source =
            Repo.insert!(%Source{
              slug: "p4rv2-#{word}-#{label}",
              name: "Inactive development bot",
              tier: :plebs,
              kind: :bot,
              access: :user,
              active: false
            })

          actor =
            Repo.insert!(%Actor{
              actor_kind: :bot,
              bot_source_id: source.id,
              label: "#{persona} development",
              metadata: SeatBinding.actor_metadata(pv, config)
            })

          binding = %{
            profile_id: profile.id,
            profile_version_id: pv.id,
            model_config_id: config.id,
            bot_actor_id: actor.id,
            binding_hash: SeatBinding.hash(pv, config)
          }

          %{label: label, config: config, dossier: dossier, binding: binding}
        end

      inventories =
        for selected <- [spec] do
          {:ok, inv} = RepairEvidence.inventory(selected["word"])
          inv
        end

      {:ok, batch} =
        Compare.freeze_evidence("p4rv2-#{word}", inventories, arms,
          now: DateTime.utc_now(),
          seed: RepairEvidence.pair_seed(case_index),
          context_options: context
        )

      for page <- batch.pages do
        spec = Enum.find(cases, &(&1["word"] == page.target["word"]))

        if id = spec["required_candidate"],
          do:
            unless(Enum.any?(page.frozen.packet["candidates"], &(&1["candidate_id"] == id)),
              do: raise("required source omitted")
            )
      end

      {:ok, cohort} =
        EvaluationCohorts.label(
          registry,
          "development",
          Enum.map(inventories, & &1.target["word"])
        )

      manifest =
        EvaluationRecords.manifest(batch,
          code_sha: String.trim(head),
          machine_manifest_hash: Digest.term(machine),
          cohort: cohort
        )

      write.(word <> "-manifest", manifest)
      write.(word <> "-packets-and-token-checks", Enum.map(batch.pages, & &1.frozen))
      %{batch: batch, manifest: manifest, word: word}
    end

  nonce = :crypto.strong_rand_bytes(32)

  File.write!(Path.join(out, "blind-nonce.private"), Base.encode16(nonce, case: :lower), [
    :exclusive
  ])

  File.chmod!(Path.join(out, "blind-nonce.private"), 0o600)

  write.("predeclaration", %{
    version: "source-faithful-experiment-v2",
    code_sha: String.trim(head),
    dataset_hash: RepairEvidence.hash(),
    cases: cases,
    max_calls: 20,
    first_outputs_only: true,
    nonce_commitment: Digest.sha256(nonce),
    prior_budget: prior,
    manifests: Enum.map(groups, &Digest.term(&1.manifest)),
    rubric: "persona-rubric-v1",
    promotion: false,
    holdouts_consumed: false
  })

  File.write!(Path.join(out, "execution.lock"), DateTime.to_iso8601(DateTime.utc_now()), [
    :exclusive
  ])

  for group <- groups do
    budget = Gateway.budget(Date.utc_today(), opts)

    unless budget.remaining_ms >= 2 * 125_000,
      do: raise("whole-pair budget exhausted; retain all remaining pairs as unrun")

    {:ok, report} =
      Compare.run_evidence(
        group.batch,
        Keyword.merge(opts,
          actor_id: operator.id,
          inventory: fn target ->
            {:ok, inv} = RepairEvidence.inventory(target["word"])
            inv
          end,
          context_options: context,
          review_pid: review,
          diagnostic_pid: self(),
          development_capture: RepairEvidence.version()
        )
      )

    export = EvaluationRecords.report(report, group.manifest)
    judgments = Compare.evidence_judgments(report)
    :ok = EvaluationRecords.validate(group.manifest, export, judgments)
    persona = group.word
    write.(persona <> "-report", export)
    write.(persona <> "-draft-judgments", judgments)
    write.(persona <> "-raw-export", Compare.evidence_export(report))

    captures =
      for c <- report.cases, r <- c.results, match?({:ok, %{state: :completed}}, r.result) do
        {:ok, receipt} = r.result

        data =
          receive do
            {:development_final, id, data} when id == receipt.attempt_id -> data
          after
            1000 -> %{capture_missing: true}
          end

        %{attempt_id: receipt.attempt_id, blind_id: r.blind_id, case_id: c.case_id, data: data}
      end

    write.(persona <> "-first-final-messages", captures)

    reviews =
      for c <- report.cases, r <- c.results, match?({:ok, %{outcome: :accepted}}, r.result) do
        {:ok, receipt} = r.result
        {:ok, paired} = EvidenceReview.inspect_attempt(review, receipt.attempt_id)
        %{blind_id: r.blind_id, case_id: c.case_id, review: paired}
      end

    write.(persona <> "-source-reviews", reviews)

    IO.puts(
      "Recorded first outputs and failures for a predeclared group; identities withheld from calibration view"
    )
  end

  [[count]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows
  unless count <= 20, do: raise("call ceiling exceeded")
after
  Gateway.pause(:development_experiment_finished, opts)
  stop = ServiceProcess.stop(opts)
  service = Repo.get_by!(Service, key: opts[:service_key])

  if service.state == :quarantined and match?({:ok, _}, stop),
    do: Gateway.recover(elem(stop, 1), opts)

  final = Repo.get_by!(Service, key: opts[:service_key])
  write.("cleanup", %{stop: inspect(stop), state: final.state, holder: final.holder_attempt_id})
  IO.puts("Experiment service stopped; gateway paused")
end
