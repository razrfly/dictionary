defmodule DevilsDictionary.Curation.Runtime do
  @moduledoc """
  The curation runtime's one entry point (#195 stage A): send one frozen
  evidence packet to the private local model, and get a validated result or a
  precise refusal, with a durable receipt.

      Runtime.run(model_config, packet, request_key: "...", actor_id: id)

  In order:

    1. The packet fits the model config's context (`Packet.fits?/2`).
    2. Readiness passes (`Readiness.check/2`): the slot, the external volume,
       the version, the served digest and the manifest on the root.
    3. The packet still matches the registry (`Packet.verify/1`), and was
       built for the config's pinned instruction.
    4. Memory is not under pressure (`Runtime.System.memory/0`).
    5. It is admitted to the one slot (`Gateway.admit/3`).
    6. It is dispatched, which is committed before sending, then sent once.
       Only a refused connection is retried, as often as configured and
       never more than the database allows (`Attempt.max_transport_retries/0`,
       2). A configuration above that is refused before admission.
    7. The answer is validated (`Contract.validate/3`) and recorded, and the
       slot is released and settled. A call that was sent and never answered
       leaves the service quarantined.
    8. Swap growth during the call pauses the service.

  It writes no composition, review, publication, claim or page row. The
  receipt is the attempt.
  """

  require Ecto.Query

  alias DevilsDictionary.Curation.Runtime.{
    Attempt,
    Authority,
    Contract,
    Endpoint,
    Gateway,
    ModelConfig,
    Ollama,
    Packet,
    Readiness,
    ServiceProcess
  }

  alias DevilsDictionary.Repo

  @doc """
  Runs one packet: a frozen map from `Packet.freeze/1`, a raw packet map, or
  a path to a packet file. Returns one of:

    * `{:ok, receipt}`: answered, whether accepted, abstained or refused on
      validation;
    * `{:replay, receipt}`: this request key has run before;
    * `{:uncertain, receipt}`: sent and unanswered, so the service is
      quarantined;
    * `{:refused, :stale}`: admitted, but the attempt lost the slot before
      this caller's next step (another caller's sweep released or
      quarantined it, or a recovery ended it). Nothing more is sent;
    * `{:refused, reason}`: otherwise, nothing was admitted.

  `opts`: `:request_key` and `:actor_id` (required), `:purpose`, and for a
  `:comparison` attempt (#298 C2) `:comparison`, `%{arm, case, snapshot}`.
  """
  def run(config_or_slug, packet, opts) do
    with {:ok, config} <- model_config(config_or_slug),
         {:ok, frozen} <- prepare(packet, opts),
         :ok <- same_instruction(frozen, config),
         :ok <- refuse(Packet.fits?(frozen, config.generation)),
         {:ok, retries} <- retries(opts),
         :ok <- ready(config, opts),
         :ok <- refuse(Packet.verify(frozen)),
         {:ok, before} <- memory_ok(opts) do
      admit_and_call(config, frozen, before, retries, opts)
    end
  end

  @doc """
  Phase 3 evidence comparison only, through the existing slot and attempt ledger.
  Requires a fresh inventory reader and a complete-request tokenizer check.
  Cannot dispatch as a request, benchmark, editor or publication attempt.
  """
  def compare_evidence(config, frozen, dossier, opts) do
    alias DevilsDictionary.Curation.Runtime.{ContextChecks, EvidencePacket}
    alias DevilsDictionary.Curation.Digest

    reader = Keyword.fetch!(opts, :inventory)
    stage = Keyword.get(opts, :task_stage)
    messages = task_messages(frozen, dossier, config.output_contract_version, stage)
    schema = task_schema(frozen, config.output_contract_version, stage)

    with false <-
           Repo.exists?(
             Ecto.Query.from(c in DevilsDictionary.Curation.Configuration,
               where: not is_nil(c.editor_enabled_version_id)
             )
           ),
         {:ok, ^dossier} <- DevilsDictionary.Curation.Agents.PanelDossiers.fetch(dossier["slug"]),
         ^config <- Repo.get(ModelConfig, config.id),
         true <- Keyword.get(opts, :purpose) == :comparison,
         true <- config.instruction_version == dossier["template_version"],
         true <-
           config.output_contract_version in ~w(evidence-selection-v1 evidence-selection-v2 evidence-selection-v3 evidence-selection-v4 evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10 evidence-selection-v11 evidence-selection-v12 evidence-selection-v13 evidence-selection-v14 evidence-selection-v15 evidence-selection-v16 evidence-selection-v17 evidence-selection-v18 evidence-selection-v19 evidence-selection-v20 evidence-selection-v21 evidence-selection-v22 pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8 evidence-task-structure-v1),
         :ok <- refuse(EvidencePacket.verify(frozen, reader.(), DateTime.utc_now())),
         :ok <-
           DevilsDictionary.Curation.Runtime.TaskStages.admit_stage(config, frozen, stage, opts),
         true <-
           is_map(Keyword.get(opts, :binding)) and
             DevilsDictionary.Curation.SeatBinding.valid?(opts[:binding]) and
             DevilsDictionary.Curation.SeatBinding.dossier_matches?(opts[:binding], dossier) and
             opts[:binding].model_config_id == config.id,
         {:ok, %{"all_fit" => true}} <-
           ContextChecks.measure(
             [config],
             messages,
             schema,
             Keyword.fetch!(opts, :context_options)
           ),
         {:ok, retries} <- retries(opts),
         :ok <- ready(config, opts),
         :ok <- refuse(EvidencePacket.verify(frozen, reader.(), DateTime.utc_now())),
         {:ok, before} <- memory_ok(opts) do
      prepared =
        Map.merge(frozen, %{
          bytes: byte_size(Jason.encode!(frozen.packet)),
          summary:
            frozen.manifest
            |> Map.put("seat_binding", Keyword.get(opts, :binding))
            |> Map.put("task_stage", stage),
          prompt_sha256: Digest.term(messages),
          evidence_fingerprint: frozen.hash,
          evaluation: %{
            dossier: dossier,
            reader: reader,
            contract: config.output_contract_version,
            stage: stage
          }
        })

      admit_and_call(config, prepared, before, retries, opts)
    else
      true -> {:refused, :editor_enabled}
      :error -> {:refused, :unknown_dossier}
      nil -> {:refused, :model_config_unknown}
      %ModelConfig{} -> {:refused, :model_config_changed}
      false -> {:refused, :incompatible_evidence_comparison}
      {:ok, _} -> {:refused, :context_exceeded}
      {:error, reason} -> {:refused, reason}
      refusal -> refusal
    end
  end

  @doc "Allowlisted synthetic decoder diagnostic through the existing comparison slot and safety guards."
  def diagnose_decoder(config, frozen, opts) do
    alias DevilsDictionary.Curation.Runtime.{DecoderDiagnostic, ContextChecks}

    with false <-
           Repo.exists?(
             Ecto.Query.from(c in DevilsDictionary.Curation.Configuration,
               where: not is_nil(c.editor_enabled_version_id)
             )
           ),
         true <- Keyword.get(opts, :purpose) == :comparison,
         ^config <- Repo.get(ModelConfig, config.id),
         true <- DecoderDiagnostic.valid?(config, frozen),
         {:ok, %{"all_fit" => true}} <-
           ContextChecks.measure(
             [config],
             frozen.decoder_diagnostic.messages,
             frozen.decoder_diagnostic.schema,
             Keyword.fetch!(opts, :context_options)
           ),
         {:ok, retries} <- retries(opts),
         :ok <- ready(config, opts),
         {:ok, before} <- memory_ok(opts) do
      admit_and_call(config, frozen, before, retries, opts)
    else
      _ -> {:refused, :invalid_decoder_diagnostic}
    end
  end

  def evidence_messages(frozen, dossier, contract \\ "evidence-selection-v1") do
    [system, user] = DevilsDictionary.Curation.Runtime.EvidencePacket.messages(frozen)

    [
      %{
        system
        | content:
            system.content <>
              "\nEditorial lens:\n" <>
              DevilsDictionary.Curation.Agents.PanelDossiers.instruction(dossier, contract)
      },
      user
    ]
    |> DevilsDictionary.Curation.EvidenceSelection.guide_messages(contract)
  end

  def task_messages(frozen, dossier, "evidence-task-structure-v1", stage),
    do: DevilsDictionary.Curation.Runtime.TaskStages.messages(frozen, dossier, stage)

  def task_messages(frozen, dossier, contract, nil),
    do: evidence_messages(frozen, dossier, contract)

  def task_schema(frozen, "evidence-task-structure-v1", stage),
    do: DevilsDictionary.Curation.Runtime.TaskStages.schema(frozen, stage)

  def task_schema(frozen, contract, nil),
    do: DevilsDictionary.Curation.EvidenceSelection.schema(frozen, contract)

  @doc """
  The structured-output smoke call of readiness: a tiny fixed packet through
  the same slot, budget and validation of shape and references. It does not
  touch the registry. Returns what `run/3` returns.
  """
  def smoke(config_or_slug, opts) do
    with {:ok, config} <- model_config(config_or_slug),
         {:ok, frozen} <-
           refuse_with_value(Packet.freeze(smoke_packet(config.instruction_version))),
         {:ok, retries} <- retries(opts),
         :ok <- ready(config, opts),
         {:ok, before} <- memory_ok(opts) do
      frozen = decorate(frozen)

      admit_and_call(
        config,
        frozen,
        before,
        retries,
        Keyword.merge(opts, purpose: :readiness_smoke, registry: false)
      )
    end
  end

  @doc "Resumes a paused service once readiness passes."
  def resume(config_or_slug, opts \\ []) do
    with {:ok, config} <- model_config(config_or_slug),
         {:ok, _report} <- readiness(config, Keyword.put(opts, :allow_paused, true)) do
      Gateway.resume(opts)
    end
  end

  @doc """
  Recovers a quarantined service. It stops the private service process and
  confirms that it, every runner it started and its port are gone, which is
  the proof that any old generation ended (`ServiceProcess.stop/1`). It then
  settles the uncertain attempt and starts the service again. The service
  stays paused until `resume/2`.

  It stops nothing unless the caller's database is the one the service is
  bound to (`Runtime.Authority`) and that database's slot is quarantined.
  Otherwise a stray `recover` could end the authoritative caller's generation.
  `Gateway.recover/2` checks the quarantine again under the row lock.
  """
  def recover(opts \\ []) do
    with :ok <- bound_here(opts),
         :ok <- quarantined(opts),
         {:ok, confirmation} <- ServiceProcess.stop(opts),
         {:ok, recovered} <- Gateway.recover(confirmation, opts),
         {:ok, started} <- ServiceProcess.start(opts) do
      {:ok, Map.put(recovered, :started, started)}
    end
  end

  defp bound_here(opts) do
    case Authority.check(opts) do
      {:ok, _identity} -> :ok
      {:error, reason, _detail} -> {:error, reason}
    end
  end

  defp quarantined(opts) do
    case Gateway.service!(Keyword.get(opts, :service_key)) do
      %{state: :quarantined} -> :ok
      _other -> {:error, :not_quarantined}
    end
  end

  # ── the call ──────────────────────────────────────────────────────────────

  defp admit_and_call(config, frozen, before, retries, opts) do
    DevilsDictionary.Curation.Runtime.Lifecycle.with_slot(opts, fn ->
      admit_and_call_locked(config, frozen, before, retries, opts)
    end)
  end

  defp admit_and_call_locked(config, frozen, before, retries, opts) do
    case Gateway.admit(config, frozen, opts) do
      {:ok, attempt} ->
        # Another caller's sweep releases an admitted attempt whose lease ran
        # out before it was dispatched. Nothing was sent (#221 A1).
        case Gateway.dispatch(attempt, opts) do
          {:ok, attempt} ->
            opts =
              Keyword.put(
                opts,
                :operation_deadline,
                System.monotonic_time(:millisecond) + Endpoint.get(:deadline_ms, opts)
              )

            case DevilsDictionary.Curation.Runtime.Residency.prepare(config, attempt, opts) do
              {:ok, mode} ->
                call(
                  attempt,
                  config,
                  frozen,
                  before,
                  Keyword.put(opts, :residency_mode, mode),
                  retries
                )

              {:uncertain, reason} ->
                case Gateway.mark_uncertain(attempt, reason, opts) do
                  {:ok, saved} -> {:uncertain, receipt(saved)}
                  {:error, :stale} -> {:refused, :stale}
                end

              {:error, reason} ->
                metrics = %{
                  "memory_before" => before,
                  "memory_after" => sample_memory(opts),
                  "residency_verified" => false
                }

                settled(
                  Gateway.fail_pre_dispatch(
                    attempt,
                    reason,
                    Keyword.put(opts, :pre_dispatch_metrics, metrics)
                  )
                )
            end

          {:error, :stale} ->
            {:refused, :stale}
        end

      {:replay, attempt} ->
        {:replay, receipt(attempt)}

      {:refused, reason} ->
        {:refused, reason}
    end
  end

  # `retries_left` was checked against the database's bound before admission,
  # so recording a retry can never break the CHECK mid-call.
  defp safe_runtime_detail(detail, %{evaluation: _}),
    do: %{
      "class" => "http_error",
      "detail_sha256" => DevilsDictionary.Curation.Digest.term(detail)
    }

  defp safe_runtime_detail(detail, frozen) do
    if Enum.any?(
         frozen.packet["candidates"],
         &((&1["expiring_text"] || []) != [] or
             (&1["kind"] == "shelf" and
                DevilsDictionary.Curation.Shelf.expiring_provider?(&1["source"])))
       ),
       do: %{
         "class" => "http_error",
         "detail_sha256" => DevilsDictionary.Curation.Digest.term(detail)
       },
       else: detail
  end

  defp call(attempt, config, frozen, before, opts, retries_left) do
    started = System.monotonic_time(:millisecond)

    reply = Ollama.chat(config, call_messages(frozen), call_schema(frozen), opts)

    if Map.has_key?(frozen, :decoder_diagnostic) and is_pid(Keyword.get(opts, :diagnostic_pid)) do
      send(
        opts[:diagnostic_pid],
        {:decoder_exchange, attempt.id,
         %{
           request:
             DevilsDictionary.Curation.Runtime.DecoderDiagnostic.request_body(config, frozen),
           captured: DevilsDictionary.Curation.Runtime.DecoderDiagnostic.capture(reply)
         }}
      )
    end

    if Map.has_key?(frozen, :evaluation) and is_pid(Keyword.get(opts, :diagnostic_pid)) do
      case DevilsDictionary.Curation.Runtime.DevelopmentCapture.exchange(
             frozen,
             reply,
             config,
             Endpoint.get(:max_output_bytes, opts),
             Keyword.get(opts, :development_capture)
           ) do
        {:ok, data} -> send(opts[:diagnostic_pid], {:source_exchange, attempt.id, data})
        _ -> :ok
      end
    end

    case reply do
      {:ok, response} ->
        finish(
          attempt,
          response,
          frozen,
          before,
          System.monotonic_time(:millisecond) - started,
          opts
        )

      {:error, {:not_sent, _reason}} when retries_left > 0 ->
        # A sweep can quarantine a dispatched attempt past its lease while a
        # refused connection is being retried.
        case Gateway.note_retry(attempt, opts) do
          {:ok, attempt} -> call(attempt, config, frozen, before, opts, retries_left - 1)
          {:error, :stale} -> {:refused, :stale}
        end

      {:error, {:not_sent, reason}} ->
        settled(Gateway.fail_pre_dispatch(attempt, reason, opts))

      {:error, {:uncertain, reason}} ->
        case Gateway.mark_uncertain(attempt, reason, opts) do
          {:ok, uncertain} -> {:uncertain, receipt(uncertain)}
          {:error, :stale} -> {:refused, :stale}
        end

      {:error, {:http, status, detail}} ->
        settled(
          Gateway.complete(
            attempt,
            %{
              outcome: :runtime_error,
              refusal_reasons: [["runtime", "http_#{status}"]],
              metrics: %{"runtime_detail" => safe_runtime_detail(detail, frozen)}
            },
            opts
          )
        )
    end
  end

  defp call_messages(%{decoder_diagnostic: r}), do: r.messages

  defp call_messages(
         %{evaluation: %{dossier: dossier, contract: contract} = evaluation} = frozen
       ),
       do: task_messages(frozen, dossier, contract, Map.get(evaluation, :stage))

  defp call_messages(frozen), do: Packet.messages(frozen)

  defp call_schema(%{decoder_diagnostic: r}), do: r.schema

  defp call_schema(%{evaluation: %{contract: contract} = evaluation} = frozen),
    do: task_schema(frozen, contract, Map.get(evaluation, :stage))

  defp call_schema(frozen), do: Contract.schema(frozen.packet)

  defp validate_response(response, %{decoder_diagnostic: _} = frozen, opts),
    do: DevilsDictionary.Curation.Runtime.DecoderDiagnostic.validate(response, frozen, opts)

  defp validate_response(
         response,
         %{evaluation: %{contract: "evidence-task-structure-v1"}} = frozen,
         opts
       ),
       do: DevilsDictionary.Curation.Runtime.TaskStages.validate_response(response, frozen, opts)

  defp validate_response(response, %{evaluation: %{reader: reader}} = frozen, opts) do
    alias DevilsDictionary.Curation.EvidenceSelection
    content = get_in(response, ["message", "content"])

    observed = %{
      "output_bytes" => if(is_binary(content), do: byte_size(content), else: 0),
      "generation_stop" =>
        if(response["done_reason"] in ["stop", "length"],
          do: response["done_reason"],
          else: "unknown"
        )
    }

    completion_codes =
      EvidenceSelection.completion_diagnostics(response, frozen.evaluation.contract)

    with true <-
           is_binary(content) and byte_size(content) <= Endpoint.get(:max_output_bytes, opts),
         true <- response["done"] == true and response["done_reason"] != "length",
         true <- completion_codes == [],
         true <- get_in(response, ["message", "tool_calls"]) in [nil, []],
         {:ok, output} <- Jason.decode(content),
         {:ok, labelled} <-
           EvidenceSelection.validate_contract(
             output,
             frozen,
             reader.(),
             DateTime.utc_now(),
             frozen.evaluation.contract
           ) do
      {:ok,
       %{
         review: %{
           selected: labelled,
           frozen: Map.drop(frozen, [:evaluation]),
           reader: reader,
           notes: Map.take(output, ~w(abstention_reason news_review)),
           assessments:
             if(
               frozen.evaluation.contract in ~w(evidence-selection-v22 pilot-v5 pilot-v7 pilot-v8),
               do: output
             )
         },
         outcome: if(labelled == [], do: :abstained, else: :accepted),
         result: %{
           "selected" =>
             Enum.map(labelled, fn item ->
               hashed =
                 Map.put(
                   Map.delete(item, "reason"),
                   "reason_sha256",
                   DevilsDictionary.Curation.Digest.sha256(item["reason"])
                 )

               if Enum.all?(
                    frozen.packet["candidates"],
                    &(get_in(&1, ["permitted_use", "license"]) == "synthetic_test")
                  ),
                  do:
                    Map.merge(hashed, %{
                      "reason" => item["reason"],
                      "reason_retention" => "synthetic_fixture_only"
                    }),
                  else: hashed
             end)
         },
         observed: observed
       }}
    else
      _ ->
        reasons =
          if is_binary(content) and byte_size(content) <= Endpoint.get(:max_output_bytes, opts) do
            case Jason.decode(content) do
              {:ok, output} ->
                EvidenceSelection.diagnostics(
                  output,
                  frozen,
                  reader.(),
                  DateTime.utc_now(),
                  frozen.evaluation.contract
                )

              _ ->
                ["invalid_json"]
            end
          else
            ["output_transport_shape"]
          end

        {:refused, ["invalid_or_stale_evidence_selection" | completion_codes ++ reasons],
         observed}
    end
  end

  defp validate_response(response, frozen, opts), do: Contract.validate(response, frozen, opts)

  defp finish(attempt, response, frozen, before, wall_ms, opts) do
    config = Repo.get!(ModelConfig, attempt.model_config_id)
    residency = DevilsDictionary.Curation.Runtime.Residency.record(config, attempt, opts)
    validation = validate_response(response, frozen, opts)

    {outcome, result, reasons, observed} =
      case validation do
        {:ok, %{outcome: outcome, result: result, observed: observed}} ->
          {outcome, result, [], observed}

        {:refused, reasons, observed} ->
          {:refused, nil, reasons, observed}
      end

    after_memory = sample_memory(opts)

    metrics =
      response
      |> runtime_metrics()
      |> Map.merge(observed)
      |> Map.merge(%{
        "wall_ms" => wall_ms,
        "thinking_tokens" => "unknown",
        "memory_before" => before,
        "memory_after" => after_memory,
        "residency_mode" => to_string(opts[:residency_mode]),
        "residency_verified" => residency == :ok
      })

    result =
      Gateway.complete(
        attempt,
        %{
          outcome: outcome,
          result: result,
          refusal_reasons: reasons,
          metrics: metrics,
          pause_reason:
            if(residency == :ok,
              do: memory_pause_reason(before, after_memory, opts),
              else: :residency_unverified
            )
        },
        opts
      )

    case {result, validation, Keyword.get(opts, :review_pid)} do
      {{:ok, saved}, {:ok, %{review: review}}, pid} when is_pid(pid) ->
        send(pid, {:evidence_review, saved.id, review})

      _ ->
        :ok
    end

    case {result, Keyword.get(opts, :diagnostic_pid)} do
      {{:ok, saved}, pid} when is_pid(pid) ->
        if Map.has_key?(frozen, :evaluation) and
             Enum.all?(
               frozen.packet["candidates"],
               &(&1["source"] == "wordnet" and is_nil(&1["expires_at"]) and
                   get_in(&1, ["permitted_use", "license"]) == "CC BY 4.0")
             ) do
          content = get_in(response, ["message", "content"])

          parsed =
            if is_binary(content) and byte_size(content) <= Endpoint.get(:max_output_bytes, opts),
              do: Jason.decode(content),
              else: :unavailable

          send(
            pid,
            {:evidence_diagnostic, saved.id,
             %{
               final_output:
                 case parsed do
                   {:ok, output} -> output
                   _ -> nil
                 end,
               source_basis: "installed WordNet CC BY 4.0; no expiring payload",
               generation_stop: response["done_reason"]
             }}
          )
        end

      _ ->
        :ok
    end

    case {result, Keyword.get(opts, :development_capture), Keyword.get(opts, :diagnostic_pid)} do
      {{:ok, saved}, version, pid}
      when version in [
             "source-faithful-development-v1",
             "source-faithful-development-v2",
             "task-structure-development-v1",
             "capability-development-v2"
           ] and
             is_pid(pid) ->
        case DevilsDictionary.Curation.Runtime.DevelopmentCapture.capture(
               frozen,
               response,
               Endpoint.get(:max_output_bytes, opts),
               version
             ) do
          {:ok, data} -> send(pid, {:development_final, saved.id, data})
          _ -> :ok
        end

      _ ->
        :ok
    end

    settled(result)
  end

  defp settled({:ok, attempt}), do: {:ok, receipt(attempt)}
  defp settled({:error, :stale}), do: {:refused, :stale}

  # Ollama reports nanoseconds. Counts it does not report stay absent, never
  # zero.
  defp runtime_metrics(response) do
    ms = fn key -> response[key] && div(response[key], 1_000_000) end

    %{
      "total_duration_ms" => ms.("total_duration"),
      "load_duration_ms" => ms.("load_duration"),
      "prompt_eval_count" => response["prompt_eval_count"],
      "prompt_eval_duration_ms" => ms.("prompt_eval_duration"),
      "eval_count" => response["eval_count"],
      "eval_duration_ms" => ms.("eval_duration")
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  # ── guards ────────────────────────────────────────────────────────────────

  defp retries(opts), do: refuse_with_value(Endpoint.transport_retries(opts))

  defp ready(config, opts) do
    case readiness(config, opts) do
      {:ok, _report} -> :ok
      {:error, reason, _report} -> {:refused, reason}
    end
  end

  defp readiness(config, opts), do: Readiness.check(config, opts)

  defp memory_ok(opts) do
    case sample_memory(opts) do
      %{"free_percent" => free} = sample when is_integer(free) ->
        if free < Endpoint.get(:pause_min_free_percent, opts) do
          Gateway.pause(:memory_pressure, opts)
          {:refused, :memory_pressure}
        else
          {:ok, sample}
        end

      unknown ->
        {:ok, unknown}
    end
  end

  defp sample_memory(opts) do
    case Endpoint.system(opts).memory() do
      {:ok, m} ->
        Map.new(
          Map.take(m, [:swap_used_bytes, :free_percent, :available_bytes, :total_bytes]),
          fn {k, v} -> {Atom.to_string(k), v} end
        )

      {:error, _} ->
        %{"unavailable" => true}
    end
  end

  defp memory_pause_reason(
         %{"swap_used_bytes" => a},
         %{"swap_used_bytes" => b, "free_percent" => free},
         opts
       ) do
    cond do
      b - a >= Endpoint.get(:pause_swap_growth_bytes, opts) -> :swap_growth
      free < Endpoint.get(:pause_min_free_percent, opts) -> :memory_pressure
      true -> nil
    end
  end

  defp memory_pause_reason(_before, _after, _opts), do: :memory_unverified

  # The instruction is the pinned config's. A packet frozen for another one
  # would be rendered under an instruction the config does not record.
  defp same_instruction(%{packet: %{"instruction_version" => version}}, %{
         instruction_version: version
       }),
       do: :ok

  defp same_instruction(%{packet: packet}, config),
    do:
      {:refused,
       {:instruction_version_mismatch, packet["instruction_version"], config.instruction_version}}

  defp refuse(:ok), do: :ok
  defp refuse({:error, reason}), do: {:refused, reason}

  defp refuse_with_value({:ok, value}), do: {:ok, value}
  defp refuse_with_value({:error, reason}), do: {:refused, reason}

  # ── inputs and outputs ────────────────────────────────────────────────────

  defp model_config(%ModelConfig{} = config), do: {:ok, config}

  defp model_config(slug) when is_binary(slug) do
    case Repo.get_by(ModelConfig, slug: slug) do
      nil -> {:refused, :model_config_unknown}
      config -> {:ok, config}
    end
  end

  defp prepare(%{packet: _, hash: _} = frozen, _opts), do: {:ok, decorate(frozen)}

  defp prepare(path, _opts) when is_binary(path) do
    case Packet.read(path) do
      {:ok, frozen} -> {:ok, decorate(frozen)}
      {:error, reason} -> {:refused, reason}
    end
  end

  defp prepare(%{} = packet, opts) do
    case Packet.freeze(packet, opts) do
      {:ok, frozen} -> {:ok, decorate(frozen)}
      {:error, reason} -> {:refused, reason}
    end
  end

  defp decorate(frozen),
    do:
      Map.merge(frozen, %{
        summary: Packet.summary(frozen),
        prompt_sha256: Packet.prompt_sha256(frozen),
        evidence_fingerprint: Packet.evidence_fingerprint(frozen)
      })

  @doc "The receipt of an attempt: what an operator is told, and what the ledger holds."
  def receipt(%Attempt{} = a) do
    %{
      attempt_id: a.id,
      request_key: a.request_key,
      purpose: a.purpose,
      state: a.state,
      outcome: a.outcome,
      result: a.result,
      refusal_reasons: a.refusal_reasons,
      metrics: a.metrics,
      fence: a.fence,
      packet_hash: a.packet_hash,
      prompt_sha256: a.prompt_sha256,
      evidence_fingerprint: a.evidence_fingerprint,
      arm: a.arm,
      comparison_case: a.comparison_case,
      model_config_id: a.model_config_id,
      transport_retries: a.transport_retries,
      reserved_ms: a.reserved_ms,
      admitted_at: a.admitted_at,
      finished_at: a.finished_at
    }
  end

  @doc """
  The fixed, fictional packet of the smoke call, under a config's
  instruction. It stays a `runtime-packet-v1` packet, so its prompt never
  moves with the packet builder.
  """
  def smoke_packet(instruction_version) do
    packet = %{
      "packet_version" => hd(Packet.versions()),
      "instruction_version" => instruction_version,
      "target" => %{"language_tag" => "en", "lexeme_ids" => [], "headwords" => ["smoke"]},
      "lead_policy" => "bierce_first_v1",
      "meanings" => [%{"meaning_id" => "m0", "kind" => "lexeme", "label" => "smoke"}],
      "candidates" => [
        %{
          "candidate_id" => "c1",
          "kind" => "content",
          "source" => "fixture",
          "excerpt" => "SMOKE, n. What rises when a quick test works at all.",
          "excerpt_sha256" =>
            DevilsDictionary.Curation.Digest.sha256(
              "SMOKE, n. What rises when a quick test works at all."
            ),
          "allowed_meanings" => ["m0"]
        }
      ],
      "priority_candidates" => []
    }

    if instruction_version in DevilsDictionary.Curation.WholeEntry.instructions() do
      packet
      |> Map.put("packet_version", "runtime-packet-v4")
      # Synthetic readiness identity only; smoke never resolves or writes registry records.
      |> Map.update!("meanings", &Enum.map(&1, fn m -> Map.put(m, "lexeme_id", 0) end))
      |> Map.update!("candidates", fn rows ->
        Enum.map(rows, &Map.put(&1, "required_meaning", "m0"))
      end)
    else
      packet
    end
  end
end
