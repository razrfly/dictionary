defmodule DevilsDictionary.Curation.Runtime.EvaluationRecords do
  @moduledoc """
  Versioned, text-free Phase 3 manifests and referential validation of exports.
  This is a record adapter for Compare, never another inference executor.
  Semantic judgments remain unmeasured until an identified human supplies them.
  """
  alias DevilsDictionary.Curation.Digest
  alias DevilsDictionary.Curation.Runtime.Compare

  def manifest(batch, opts) do
    record =
      %{
        version: "persona-evaluation-manifest-v1",
        batch: batch.batch,
        code_sha: Keyword.fetch!(opts, :code_sha),
        machine_manifest_hash: Keyword.fetch!(opts, :machine_manifest_hash),
        persona: batch.persona,
        dossier_hash: batch.dossier_hash,
        policy: "substantive-common-cut-v2",
        rubric_version: "persona-rubric-v1",
        seed: batch.seed,
        frozen_at: batch.frozen_at,
        scope: "development; not unseen holdouts",
        arms:
          Enum.map(batch.arms, fn arm ->
            %{
              label: arm.label,
              config_id: arm.config.id,
              config_hash: arm.config.config_hash,
              manifest_digest: arm.config.manifest_digest,
              binding: arm.binding,
              model:
                Map.take(arm.config, [
                  :model_name,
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
        cases:
          batch.pages
          |> Enum.with_index(1)
          |> Enum.map(fn {page, n} ->
            %{
              case_id: "#{batch.batch}:page-#{n}:1",
              target: page.target,
              evidence_hash: page.frozen.hash,
              candidates: page.frozen.manifest["candidates"]
            }
          end)
      }
      |> json()

    case Keyword.get(opts, :cohort) do
      nil ->
        record

      cohort ->
        unless DevilsDictionary.Curation.Runtime.EvaluationCohorts.valid_label?(
                 cohort,
                 Enum.map(record["cases"], & &1["target"])
               ),
               do: raise(ArgumentError, "invalid or reserved panel cohort")

        record
        |> Map.put("version", "persona-evaluation-manifest-v2")
        |> Map.put("scope", cohort["role"])
        |> Map.put("cohort", cohort)
    end
  end

  def report(report, manifest) do
    report
    |> Compare.evidence_export()
    |> Map.put(
      :version,
      if(manifest["version"] == "persona-evaluation-manifest-v2",
        do: "persona-comparison-v2",
        else: "persona-comparison-v1"
      )
    )
    |> Map.put(:status, "draft")
    |> Map.put(:cohort_role, manifest["scope"])
    |> Map.put(:cohort_registry_hash, get_in(manifest, ["cohort", "registry_hash"]))
    |> Map.put(:manifest_hash, Digest.term(manifest))
    |> Map.put(:code_sha, manifest["code_sha"])
    |> Map.put(:machine_manifest_hash, manifest["machine_manifest_hash"])
    |> Map.put(:rubric_version, manifest["rubric_version"])
    |> json()
  end

  @doc "Reject case, model, binding, dossier, code, rubric or judgment-reference disagreement."
  def validate(manifest, report, judgments, opts \\ []) do
    judgments = json(judgments)

    mode =
      if report["status"] == "completed", do: :completed, else: Keyword.get(opts, :mode, :draft)

    with true <-
           manifest["version"] in ~w(persona-evaluation-manifest-v1 persona-evaluation-manifest-v2),
         true <-
           {manifest["version"], report["version"]} in [
             {"persona-evaluation-manifest-v1", "persona-comparison-v1"},
             {"persona-evaluation-manifest-v2", "persona-comparison-v2"}
           ],
         true <-
           manifest["version"] == "persona-evaluation-manifest-v1" or
             (report["cohort_role"] == manifest["scope"] and
                report["cohort_registry_hash"] == get_in(manifest, ["cohort", "registry_hash"])),
         true <- cohort_valid?(manifest, mode),
         true <- Regex.match?(~r/^[0-9a-f]{40}$/, manifest["code_sha"]),
         true <- Regex.match?(~r/^[0-9a-f]{64}$/, manifest["machine_manifest_hash"]),
         true <- report["manifest_hash"] == Digest.term(manifest),
         true <-
           Enum.all?(
             ~w(batch persona dossier_hash code_sha machine_manifest_hash rubric_version),
             &(report[&1] == manifest[&1])
           ),
         true <- length(manifest["arms"]) in 2..8,
         true <- unique?(manifest["arms"], "label") and unique?(manifest["cases"], "case_id"),
         true <- unique?(report["cases"], "case_id"),
         true <-
           Enum.sort(Enum.map(report["cases"], & &1["case_id"])) ==
             Enum.sort(Enum.map(manifest["cases"], & &1["case_id"])),
         true <- Enum.all?(report["cases"], &case_matches?(&1, manifest)),
         true <- judgments_match?(judgments, report, mode),
         true <- completion_valid?(report, judgments, mode) do
      :ok
    else
      _ -> {:error, :evaluation_reference_mismatch}
    end
  rescue
    _ -> {:error, :evaluation_reference_mismatch}
  end

  @doc "Complete a scored record only after strict reconciliation; no model promotion."
  def complete(manifest, report, judgments) do
    judgments = json(judgments)

    scored =
      report
      |> Map.put("status", "completed")
      |> Map.put("judgments_hash", Digest.term(judgments))
      |> put_in(["scorecard", "semantic_ratings"], semantic_summary(judgments))

    case validate(manifest, scored, judgments, mode: :completed) do
      :ok -> {:ok, scored}
      error -> error
    end
  end

  defp completion_valid?(report, judgments, :completed),
    do:
      report["status"] == "completed" and report["judgments_hash"] == Digest.term(judgments) and
        report["scorecard"]["semantic_ratings"] == semantic_summary(judgments)

  defp completion_valid?(report, _judgments, :draft), do: report["status"] in [nil, "draft"]
  defp completion_valid?(_, _, _), do: false

  defp semantic_summary(judgments) do
    choices = Enum.flat_map(judgments, & &1["choice_judgments"])

    %{
      "judged_responses" => length(judgments),
      "assessable_selected_choices" => length(choices),
      "unassessable_responses" =>
        Enum.count(
          judgments,
          &(get_in(&1, ["response", "detail", "outcome"]) not in ~w(accepted abstained))
        ),
      "supported" => Enum.count(choices, &(&1["grounding"] == "supported")),
      "wrong" => Enum.count(choices, &(&1["grounding"] == "wrong")),
      "insufficient" => Enum.count(choices, &(&1["grounding"] == "insufficient")),
      "bad_reasons" =>
        Enum.count(choices, &(&1["reason_support"] in ~w(unsupported misattributed))),
      "supported_reasons" => Enum.count(choices, &(&1["reason_support"] == "supported")),
      "insufficient_reasons" => Enum.count(choices, &(&1["reason_support"] == "insufficient")),
      "useful_responses" => Enum.count(judgments, &(&1["ratings"]["usefulness"] in [2, 3]))
    }
  end

  defp case_matches?(record, manifest) do
    original = Enum.find(manifest["cases"], &(&1["case_id"] == record["case_id"]))
    arms = Map.new(manifest["arms"], &{&1["label"], &1})

    record["evidence_hash"] == original["evidence_hash"] and
      record["target"] == original["target"] and
      record["evidence"]["candidates"] == original["candidates"] and
      unique?(record["results"], "arm") and
      Enum.sort(Enum.map(record["results"], & &1["arm"])) == Enum.sort(Map.keys(arms)) and
      Enum.all?(record["results"], fn result ->
        arm = arms[result["arm"]]
        detail = result["result"]["detail"]

        Enum.all?(
          ~w(config_id config_hash manifest_digest binding model),
          &(result[&1] == arm[&1])
        ) and
          (not is_map(detail) or is_nil(detail["model_config_id"]) or
             detail["model_config_id"] == arm["config_id"])
      end)
  end

  defp cohort_valid?(manifest, mode) do
    case manifest["version"] do
      "persona-evaluation-manifest-v1" ->
        mode == :draft

      "persona-evaluation-manifest-v2" ->
        manifest["scope"] == manifest["cohort"]["role"] and
          DevilsDictionary.Curation.Runtime.EvaluationCohorts.valid_label?(
            manifest["cohort"],
            Enum.map(manifest["cases"], & &1["target"])
          )

      _ ->
        false
    end
  end

  defp judgments_match?(judgments, report, mode) do
    expected = for c <- report["cases"], r <- c["results"], into: %{}, do: {r["blind_id"], {c, r}}

    length(judgments) == map_size(expected) and unique?(judgments, "blind_id") and
      Enum.all?(judgments, fn j ->
        case expected[j["blind_id"]] do
          {c, r} ->
            j["case_id"] == c["case_id"] and j["evidence_hash"] == c["evidence_hash"] and
              not Map.has_key?(j, "model_config_id") and not Map.has_key?(j, "arm") and
              inspection_sources_match?(j, c) and
              DevilsDictionary.Curation.Runtime.JudgmentValidation.valid?(
                j,
                r,
                Enum.map(c["evidence"]["candidates"], & &1["candidate_id"]),
                mode
              )

          _ ->
            false
        end
      end)
  end

  defp inspection_sources_match?(%{"review_receipt" => %{"source_refs" => refs}}, record) do
    Enum.all?(refs, fn ref ->
      ref ==
        Enum.find(record["evidence"]["candidates"], &(&1["candidate_id"] == ref["candidate_id"]))
    end)
  end

  defp inspection_sources_match?(_, _), do: true

  defp unique?(rows, key), do: length(rows) == length(Enum.uniq_by(rows, & &1[key]))
  defp json(value), do: value |> Jason.encode!() |> Jason.decode!()
end
