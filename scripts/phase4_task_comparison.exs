# Explicit prepare / execute modes. Execute requires a predeclared frozen receipt.
require Ecto.Query
alias DevilsDictionary.Repo
alias DevilsDictionary.Curation.{Profiles, Configurations, SeatBinding, Digest}
alias DevilsDictionary.Curation.Agents.PanelDossiers
alias DevilsDictionary.Curation.Runtime

alias DevilsDictionary.Curation.Runtime.{
  TaskEvidence,
  TaskComparison,
  EvidencePacket,
  ContextChecks,
  Provenance,
  ModelConfig,
  ServiceProcess,
  Ollama,
  Gateway,
  Service
}

alias DevilsDictionary.Sources.{Source, Actor}
Logger.configure(level: :warning)
[mode] = System.argv()
true = mode in ~w(prepare execute)
true = System.get_env("MIX_ENV") == "test"

true =
  Repo.config()[:database] == "devils_dictionary_testp4tasklive" and Repo.config()[:port] == 5434

Application.ensure_all_started([:ecto_sql, :req])
{:ok, _} = Repo.start_link(pool: DBConnection.ConnectionPool, pool_size: 3)
Application.delete_env(:devils_dictionary, :curation_runtime)
Application.delete_env(:devils_dictionary, :curation_runtime_req_options)
true = Runtime.Endpoint.system([]) == Runtime.System and Runtime.Endpoint.req_options() == []
out = System.fetch_env!("DD_EXPERIMENT_OUTPUT")

write = fn name, data ->
  File.write!(Path.join(out, name <> ".json"), Jason.encode!(data, pretty: true))
end

read = fn name -> Path.join(out, name <> ".json") |> File.read!() |> Jason.decode!() end
prior = read.("prior-budget")
true = prior["day"] == Date.to_iso8601(Date.utc_today())
true = prior["total_charged_ms"] + 1_125_000 <= 1_800_000

opts = [
  run_dir: Path.join(out, "runtime"),
  service_key: "p4-task-structure-v1",
  daily_budget_ms: 1_800_000 - prior["total_charged_ms"],
  transport_retries: 0
]

context = [
  python: "/Volumes/LLM Models/dictionary/private/phase2-tokenizer-venv/bin/python",
  assets: "/Volumes/LLM Models/dictionary/private/context-tokenizers/verified"
]

[["7693849764459364596"]] =
  Repo.query!("SELECT system_identifier::text FROM pg_control_system()").rows

[[0]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows
File.mkdir_p!(opts[:run_dir])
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

  true = online
  {head, 0} = System.cmd("git", ["rev-parse", "HEAD"])
  {"", 0} = System.cmd("git", ["status", "--porcelain"])

  if mode == "prepare" do
    false = File.exists?(Path.join(out, "freeze.json"))
    reviewer = DevilsDictionary.CurationFixtures.account([:reviewer])
    author = DevilsDictionary.CurationFixtures.account([:contributor])
    operator = DevilsDictionary.CurationFixtures.actor!(reviewer)
    %{profiles: profiles} = Configurations.seed!()

    groups =
      for {spec, index} <- Enum.with_index(TaskEvidence.cases()) do
        word = spec["word"]
        persona = spec["persona"]
        {:ok, dossier} = PanelDossiers.fetch(persona)
        profile = Enum.find(profiles, &(&1.slug == persona))
        body = DevilsDictionary.Curation.Agents.Persona.body(dossier)

        pv =
          case Profiles.add_version(
                 author,
                 profile.id,
                 Map.merge(Map.new(body, fn {k, v} -> {String.to_existing_atom(k), v} end), %{
                   reason: "Bounded task-structure development; inactive"
                 })
               ) do
            {:ok, v} ->
              v

            {:error, {:duplicate_version, id}} ->
              Repo.get!(DevilsDictionary.Curation.ProfileVersion, id)
          end

        arms =
          for {label, contract} <- [
                {"A", "evidence-selection-v14"},
                {"B", "evidence-task-structure-v1"}
              ] do
            {:ok, config} =
              Provenance.register(
                "qwen3.5:9b",
                "p4task-#{word}-#{String.downcase(label)}",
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

            true =
              config.weights_digest ==
                "dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c"

            source =
              Repo.insert!(%Source{
                slug: "p4task-#{word}-#{String.downcase(label)}",
                name: "Inactive development bot",
                tier: :plebs,
                kind: :bot,
                access: :user,
                active: false
              })

            bot =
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
              bot_actor_id: bot.id,
              binding_hash: SeatBinding.hash(pv, config)
            }

            %{label: label, config: config, binding: binding}
          end

        {:ok, inventory} = TaskEvidence.inventory(word)
        {:ok, frozen} = EvidencePacket.build(inventory, now: DateTime.utc_now())
        true = length(frozen.packet["candidates"]) == 1
        :ok = EvidencePacket.verify(frozen, inventory, DateTime.utc_now())
        candidate = hd(frozen.packet["candidates"])
        ids = Enum.map(candidate["spans"], & &1["evidence_id"])

        subsets =
          for mask <- 1..(Bitwise.bsl(1, length(ids)) - 1),
              do:
                Enum.with_index(ids)
                |> Enum.filter(fn {_, i} -> Bitwise.band(mask, Bitwise.bsl(1, i)) != 0 end)
                |> Enum.map(&elem(&1, 0))

        relations =
          if candidate["kind"] == "news",
            do: ~w(literal reported_event editorial_analogy),
            else: ~w(literal editorial_analogy)

        nominations =
          for subset <- subsets,
              relation <- relations,
              do: %{
                "decision" => "select",
                "selected" => [
                  %{
                    "candidate_id" => candidate["candidate_id"],
                    "meaning_id" => hd(candidate["meaning_ids"]),
                    "evidence_ids" => subset,
                    "relation" => relation
                  }
                ]
              }

        requests =
          for arm <- arms,
              stage <-
                if(arm.label == "A",
                  do: [nil],
                  else:
                    [%{"kind" => "nominate"}] ++
                      Enum.map(
                        nominations,
                        &%{"kind" => "explain", "nomination" => &1, "parent_attempt_id" => 0}
                      )
                ) do
            messages =
              Runtime.task_messages(frozen, dossier, arm.config.output_contract_version, stage)

            schema = Runtime.task_schema(frozen, arm.config.output_contract_version, stage)

            {:ok, %{"all_fit" => true} = check} =
              ContextChecks.measure([arm.config], messages, schema, context)

            %{
              arm: arm.label,
              stage: stage,
              body: Ollama.request_body(arm.config, messages, schema),
              token_check: check
            }
          end

        write.(word <> "-requests", requests)

        %{
          word: word,
          persona: persona,
          dossier: dossier,
          dossier_hash: PanelDossiers.hash(dossier),
          frozen: frozen,
          arms:
            Enum.map(arms, fn arm ->
              %{
                arm
                | config:
                    Map.take(arm.config, [
                      :id,
                      :config_hash,
                      :model_name,
                      :manifest_digest,
                      :weights_digest,
                      :quantization,
                      :runtime_version,
                      :template_digest,
                      :generation,
                      :instruction_version,
                      :output_contract_version
                    ])
              }
            end),
          order: if(rem(index, 2) == 0, do: ["A", "B"], else: ["B", "A"])
        }
      end

    nonce = :crypto.strong_rand_bytes(32)

    File.write!(Path.join(out, "blind-nonce.private"), Base.encode16(nonce, case: :lower), [
      :exclusive
    ])

    write.("freeze", %{
      version: "task-structure-development-v1",
      code_sha: String.trim(head),
      dataset_hash: TaskEvidence.hash(),
      operator_id: operator.id,
      groups: groups,
      prior_budget: prior,
      max_calls: 9,
      reservation_ms: 1_125_000,
      nonce_commitment: Digest.sha256(nonce),
      qualification: "HOLD",
      human_ratings: nil
    })

    IO.puts(
      "Prepared exact packets, immutable bindings and every possible stage-two request envelope; no inference"
    )
  else
    plan = read.("freeze")
    true = plan["code_sha"] == String.trim(head)
    true = plan["dataset_hash"] == TaskEvidence.hash()
    true = File.exists?(Path.join(out, "predeclaration-posted.json"))

    File.write!(Path.join(out, "execution.lock"), DateTime.to_iso8601(DateTime.utc_now()), [
      :exclusive
    ])

    Enum.reduce(plan["groups"], {false, 0}, fn group, {halted, extra_ms} ->
      case_start = System.monotonic_time(:millisecond)
      budget_before = Gateway.budget(Date.utc_today(), opts)
      word = group["word"]

      if halted or budget_before.remaining_ms - extra_ms < 375_000 do
        write.(word <> "-not-run", %{reason: "halt or insufficient whole-case reservation"})
        {true, extra_ms}
      else
        {:ok, inventory} = TaskEvidence.inventory(word)

        frozen = %{
          packet: group["frozen"]["packet"],
          hash: group["frozen"]["hash"],
          manifest: group["frozen"]["manifest"]
        }

        {:ok, dossier} = PanelDossiers.fetch(group["persona"])
        true = Digest.term(dossier) == Digest.term(group["dossier"])
        expected = read.(word <> "-requests")

        results =
          for label <- group["order"] do
            arm = Enum.find(group["arms"], &(&1["label"] == label))
            config = Repo.get!(ModelConfig, arm["config"]["id"])
            true = config.config_hash == arm["config"]["config_hash"]
            binding = Map.new(arm["binding"], fn {k, v} -> {String.to_existing_atom(k), v} end)

            result =
              TaskComparison.run_arm(label, fn stage_label, stage ->
                body =
                  Ollama.request_body(
                    config,
                    Runtime.task_messages(frozen, dossier, config.output_contract_version, stage),
                    Runtime.task_schema(frozen, config.output_contract_version, stage)
                  )

                true =
                  Enum.any?(
                    expected,
                    &(&1["arm"] == label and Digest.term(&1["body"]) == Digest.term(body))
                  )

                started = System.monotonic_time(:millisecond)

                result =
                  Runtime.compare_evidence(
                    config,
                    frozen,
                    dossier,
                    Keyword.merge(opts,
                      actor_id: plan["operator_id"],
                      inventory: fn -> inventory end,
                      binding: binding,
                      purpose: :comparison,
                      comparison: %{
                        arm: stage_label,
                        case: "p4task-#{word}:page:1",
                        snapshot: frozen.hash
                      },
                      request_key: "p4task:#{word}:#{stage_label}",
                      task_stage: stage,
                      context_options: context,
                      diagnostic_pid: self(),
                      development_capture: TaskEvidence.version()
                    )
                  )

                {receipt, output, captured} =
                  case result do
                    {:ok, receipt} ->
                      exchange =
                        receive do
                          {:source_exchange, id, data} when id == receipt.attempt_id -> data
                        after
                          1000 -> raise("missing first-response exchange; stop")
                        end

                      true = Digest.term(exchange.request) == Digest.term(body)
                      content = get_in(exchange, [:captured, :response, "message", "content"])

                      output =
                        case Jason.decode(content || "") do
                          {:ok, parsed} -> parsed
                          _ -> nil
                        end

                      receive do
                        {:development_final, id, _} when id == receipt.attempt_id -> :ok
                      after
                        1000 -> raise("missing first-output capture")
                      end

                      {receipt, output, exchange}

                    other ->
                      {%{state: :not_completed, outcome: :runtime_error, refusal: inspect(other)},
                       nil, nil}
                  end

                row = %{
                  label: stage_label,
                  receipt: receipt,
                  output: output,
                  exchange: captured,
                  whole_stage_wall_ms: System.monotonic_time(:millisecond) - started
                }

                write.(word <> "-" <> stage_label <> "-first", row)

                if row.whole_stage_wall_ms > 125_000,
                  do: raise("stage exceeded deadline plus overhead reservation; no further calls")

                row
              end)

            ids =
              Enum.map(result.stages, &Map.get(&1.receipt, :attempt_id)) |> Enum.reject(&is_nil/1)

            [[charged]] =
              Repo.query!(
                "SELECT coalesce(sum(amount_ms),0) FROM inference_ledger_entries WHERE kind='charge' AND attempt_id=ANY($1)",
                [ids]
              ).rows

            result =
              Map.merge(result, %{
                ledger_charged_ms: charged,
                conservative_case_cost_ms: max(charged, result.total_wall_ms),
                overhead_ms: max(result.total_wall_ms - charged, 0)
              })

            write.(word <> "-" <> label <> "-complete-case", result)
            result
          end

        IO.puts("Preserved both complete-case first outcomes")
        case_wall = System.monotonic_time(:millisecond) - case_start
        budget_after = Gateway.budget(Date.utc_today(), opts)
        ledger_delta = budget_after.charged_ms - budget_before.charged_ms
        added = max(case_wall - ledger_delta, 0)

        write.(word <> "-accounting", %{
          total_pair_wall_ms: case_wall,
          ledger_charged_ms: ledger_delta,
          additional_overhead_ms: added,
          conservative_pair_cost_ms: max(case_wall, ledger_delta),
          previous_extra_ms: extra_ms
        })

        stopped =
          Enum.any?(results, fn r ->
            Enum.any?(r.stages, fn stage ->
              stage.receipt.state != :completed or
                "packet_stale" in Map.get(stage.receipt, :refusal_reasons, [])
            end)
          end)

        {stopped, extra_ms + added}
      end
    end)

    [[count]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows
    true = count <= 9
  end
after
  Gateway.pause(:task_comparison_finished, opts)
  stop = ServiceProcess.stop(opts)

  if service = Repo.get_by(Service, key: opts[:service_key]) do
    if service.state == :quarantined and match?({:ok, _}, stop),
      do: Gateway.recover(elem(stop, 1), opts)
  end

  write.(mode <> "-cleanup", %{
    stop: inspect(stop),
    service:
      case Repo.get_by(Service, key: opts[:service_key]) do
        nil -> nil
        svc -> Map.take(svc, [:state, :holder_attempt_id])
      end
  })

  IO.puts("Inference service stopped; gateway paused")
end
