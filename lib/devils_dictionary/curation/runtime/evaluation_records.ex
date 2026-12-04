defmodule DevilsDictionary.Curation.Runtime.EvaluationRecords do
  @moduledoc """
  Versioned, text-free Phase 3 manifests and referential validation of exports.
  This is a record adapter for Compare, never another inference executor.
  Semantic judgments remain unmeasured until an identified human supplies them.
  """
  alias DevilsDictionary.Curation.Digest
  alias DevilsDictionary.Curation.Runtime.Compare

  def manifest(batch, opts) do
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
  end

  def report(report, manifest) do
    report
    |> Compare.evidence_export()
    |> Map.put(:manifest_hash, Digest.term(manifest))
    |> Map.put(:code_sha, manifest["code_sha"])
    |> Map.put(:machine_manifest_hash, manifest["machine_manifest_hash"])
    |> Map.put(:rubric_version, manifest["rubric_version"])
    |> json()
  end

  @doc "Reject case, model, binding, dossier, code, rubric or judgment-reference disagreement."
  def validate(manifest, report, judgments) do
    judgments = json(judgments)

    with true <- manifest["version"] == "persona-evaluation-manifest-v1",
         true <- report["version"] == "persona-comparison-v1",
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
         true <- judgments_match?(judgments, report) do
      :ok
    else
      _ -> {:error, :evaluation_reference_mismatch}
    end
  rescue
    _ -> {:error, :evaluation_reference_mismatch}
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

  defp judgments_match?(judgments, report) do
    expected =
      for c <- report["cases"],
          r <- c["results"],
          into: %{},
          do: {r["blind_id"], {c["case_id"], c["evidence_hash"]}}

    length(judgments) == map_size(expected) and unique?(judgments, "blind_id") and
      Enum.all?(judgments, fn j ->
        j["version"] == "persona-judgment-v1" and
          expected[j["blind_id"]] == {j["case_id"], j["evidence_hash"]} and
          is_nil(j["model_config_id"]) and is_nil(j["arm"]) and ratings_valid?(j)
      end)
  end

  defp ratings_valid?(judgment) do
    ratings = judgment["ratings"]
    fidelity = ratings["persona_fidelity"]
    usefulness = ratings["usefulness"]

    valid_values =
      fidelity in ["unmeasured", 0, 1, 2] and usefulness in ["unmeasured", 0, 1, 2, 3]

    measured = Enum.any?(Map.values(ratings), &(&1 != "unmeasured"))

    valid_values and
      (not measured or
         (is_binary(judgment["rater"]) and judgment["rater"] != "" and
            is_binary(judgment["rated_at"]) and
            match?({:ok, _, _}, DateTime.from_iso8601(judgment["rated_at"]))))
  end

  defp unique?(rows, key), do: length(rows) == length(Enum.uniq_by(rows, & &1[key]))
  defp json(value), do: value |> Jason.encode!() |> Jason.decode!()
end
