# Operational synthetic diagnostic only. No app, editor, publication or source ingestion starts.
alias DevilsDictionary.Repo
alias DevilsDictionary.Curation.Digest
alias DevilsDictionary.Curation.Runtime

alias DevilsDictionary.Curation.Runtime.{
  DecoderDiagnostic,
  PrivateDiagnosticRepo,
  Provenance,
  ContextChecks,
  Ollama,
  ServiceProcess,
  Gateway,
  Service
}

Logger.configure(level: :warning)
pool = PrivateDiagnosticRepo.start!()
# Remove only this operational test VM’s HTTP/system mocks; never alter host config.
Application.delete_env(:devils_dictionary, :curation_runtime)
Application.delete_env(:devils_dictionary, :curation_runtime_req_options)

unless DevilsDictionary.Curation.Runtime.Endpoint.system([]) ==
         DevilsDictionary.Curation.Runtime.System and
         DevilsDictionary.Curation.Runtime.Endpoint.req_options() == [],
       do: raise("test-only runtime overrides remain")

_ = Jason.encode!(DecoderDiagnostic.conditions())
out = System.fetch_env!("DD_EXPERIMENT_OUTPUT")
File.mkdir_p!(out)

write = fn name, value ->
  File.write!(Path.join(out, name <> ".json"), Jason.encode!(value, pretty: true))
end

write.("pool", Map.drop(pool, [:pid]))
prior = System.fetch_env!("DD_PRIOR_BUDGET_RECEIPT") |> File.read!() |> Jason.decode!()

unless prior["day"] == Date.to_iso8601(Date.utc_today()) and
         prior["total_charged_ms"] + 4 * 125_000 <= 1_800_000,
       do: raise("aggregate daily budget unavailable")

[[0]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows

{:ok, working} =
  Postgrex.start_link(
    hostname: "127.0.0.1",
    port: 5434,
    username: "postgres",
    database: "devils_dictionary_v2",
    parameters: [default_transaction_read_only: "on"]
  )

[["7693849764459364596", 0, 0]] =
  Postgrex.query!(
    working,
    "SELECT (SELECT system_identifier::text FROM pg_control_system()), (SELECT count(*) FROM inference_attempts WHERE state IN ('admitted','dispatched','uncertain')), (SELECT count(*) FROM curation_configurations WHERE editor_enabled_version_id IS NOT NULL)",
    []
  ).rows

[[0]] =
  Postgrex.query!(
    working,
    "SELECT count(*) FROM inference_services WHERE state <> 'paused' OR holder_attempt_id IS NOT NULL",
    []
  ).rows

actor =
  DevilsDictionary.CurationFixtures.actor!(DevilsDictionary.CurationFixtures.account([:reviewer]))

opts = [
  service_key: "p4-decoder-diagnostic-v1-live",
  run_dir: Path.join(out, "runtime"),
  daily_budget_ms: 1_800_000 - prior["total_charged_ms"]
]

File.mkdir_p!(opts[:run_dir])
{:ok, %{free_percent: free}} = DevilsDictionary.Curation.Runtime.System.memory()
if free < 40, do: raise("quiet admission unavailable")
{:ok, _} = ServiceProcess.start(opts)

try do
  ready =
    Enum.reduce_while(1..60, false, fn _, _ ->
      case Ollama.version(opts) do
        {:ok, _} ->
          {:halt, true}

        _ ->
          receive do
          after
            250 -> {:cont, false}
          end
      end
    end)

  unless ready, do: raise("listener unavailable")

  context = [
    python: "/Volumes/LLM Models/dictionary/private/phase2-tokenizer-venv/bin/python",
    assets: "/Volumes/LLM Models/dictionary/private/context-tokenizers/verified"
  ]

  configs =
    Map.new(~w(A B C D), fn label ->
      {:ok, c} =
        Provenance.register(
          "qwen3.5:9b",
          "decoder-v1-" <> String.downcase(label),
          actor.id,
          Keyword.merge(opts,
            instruction_version: DecoderDiagnostic.instruction(),
            output_contract_version: DecoderDiagnostic.contract(label),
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

      unless c.weights_digest ==
               "dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c",
             do: raise("artifact changed")

      {label, c}
    end)

  {head, 0} = System.cmd("git", ["rev-parse", "HEAD"])
  {"", 0} = System.cmd("git", ["status", "--porcelain"])

  frozen =
    for id <- DecoderDiagnostic.cases(), label <- DecoderDiagnostic.order(id) do
      c = configs[label]
      f = DecoderDiagnostic.freeze(c, id)

      {:ok, %{"all_fit" => true} = tokens} =
        ContextChecks.measure(
          [c],
          f.decoder_diagnostic.messages,
          f.decoder_diagnostic.schema,
          context
        )

      body = DecoderDiagnostic.request_body(c, f)
      wire = Jason.encode!(body)
      true = hd(tokens["models"])["wire_sha256"] == Digest.sha256(wire)
      %{case_id: id, label: label, config: c, frozen: f, tokens: tokens, body: body, wire: wire}
    end

  pins =
    for {label, c} <- configs, into: %{}, do: {label, Map.from_struct(c) |> Map.drop([:__meta__])}

  write.("predeclaration", %{
    version: "decoder-diagnostic-v1",
    code_sha: String.trim(head),
    conditions: DecoderDiagnostic.conditions(),
    configs: pins,
    prior_budget: prior,
    case_order: DecoderDiagnostic.cases(),
    arm_orders: Map.new(DecoderDiagnostic.cases(), &{&1, DecoderDiagnostic.order(&1)}),
    max_calls: 12,
    purpose: "execution reliability only; not persona quality or qualification",
    first_only: true,
    expected: Map.new(DecoderDiagnostic.cases(), &{&1, DecoderDiagnostic.spec(&1).expected})
  })

  for cell <- frozen do
    write.("#{cell.case_id}-#{cell.label}-frozen", Map.drop(cell, [:config]))
  end

  File.write!(Path.join(out, "execution.lock"), DateTime.to_iso8601(DateTime.utc_now()), [
    :exclusive
  ])

  {results, _} =
    Enum.map_reduce(frozen, false, fn cell, halted ->
      c = cell.config
      f = cell.frozen
      first_in_block = cell.label == hd(DecoderDiagnostic.order(cell.case_id))
      budget = Gateway.budget(Date.utc_today(), opts)
      halted = halted or (first_in_block and budget.remaining_ms < 4 * 125_000)

      result =
        if halted,
          do: {:refused, :not_run_after_halt},
          else:
            Runtime.diagnose_decoder(
              c,
              f,
              Keyword.merge(opts,
                purpose: :comparison,
                actor_id: actor.id,
                diagnostic_pid: self(),
                context_options: context,
                request_key: "decoder-v1:#{cell.case_id}:#{cell.label}",
                comparison: %{
                  arm: cell.label,
                  case: "decoder-v1:#{String.downcase(cell.case_id)}:1",
                  snapshot: f.hash
                }
              )
            )

      completed = match?({:ok, %{state: :completed}}, result)

      exchanges =
        case result do
          {_, %{attempt_id: aid}} ->
            receive do
              {:decoder_exchange, ^aid, data} -> [data]
            after
              1000 -> [%{capture_missing: true}]
            end

          _ ->
            []
        end

      # Transport retries are retained as additional exchanges, not new semantic tries.
      exchanges =
        Enum.reduce(1..2, exchanges, fn _, acc ->
          receive do
            {:decoder_exchange, _, data} -> acc ++ [data]
          after
            0 -> acc
          end
        end)

      row = %{
        case_id: cell.case_id,
        label: cell.label,
        result:
          case result do
            {status, %{} = detail} -> %{status: status, detail: detail}
            {status, reason} -> %{status: status, reason: inspect(reason)}
          end,
        exchanges: exchanges,
        expected: cell.frozen.decoder_diagnostic.spec.expected
      }

      write.("#{cell.case_id}-#{cell.label}-result", row)
      IO.puts("Recorded one synthetic first outcome")
      {row, halted or not completed}
    end)

  write.("results", results)
  [[count]] = Repo.query!("SELECT count(*) FROM inference_attempts").rows
  unless count <= 12, do: raise("call ceiling exceeded")
after
  Gateway.pause(:decoder_diagnostic_finished, opts)
  stop = ServiceProcess.stop(opts)
  service = Repo.get_by!(Service, key: opts[:service_key])

  if service.state == :quarantined and match?({:ok, _}, stop),
    do: Gateway.recover(elem(stop, 1), opts)

  final = Repo.get_by!(Service, key: opts[:service_key])
  write.("cleanup", %{stop: inspect(stop), state: final.state, holder: final.holder_attempt_id})
  IO.puts("Diagnostic inference stopped; gateway paused")
end
