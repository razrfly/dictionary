defmodule DevilsDictionary.Curation.Runtime.DevelopmentCapture do
  @moduledoc """
  Opt-in final-message capture for the exact non-expiring development dataset.
  Includes invalid/truncated final output and guarded decoded exchanges; never hidden reasoning.
  Cannot authorize another provider, payload, expiry or caller-labelled license.
  """
  alias DevilsDictionary.Curation.Runtime.{DevelopmentEvidence, RepairEvidence, EvidencePacket}

  def capture(frozen, response, max_bytes),
    do: capture(frozen, response, max_bytes, DevelopmentEvidence.version())

  def capture(frozen, response, max_bytes, version)
      when version in [
             "source-faithful-development-v1",
             "source-faithful-development-v2",
             "task-structure-development-v1",
             "capability-development-v2",
             "granite-development-v1",
             "granite-development-v2"
           ] do
    dataset =
      case version do
        "source-faithful-development-v1" -> DevelopmentEvidence
        "source-faithful-development-v2" -> RepairEvidence
        "task-structure-development-v1" -> DevilsDictionary.Curation.Runtime.TaskEvidence
        "capability-development-v2" -> DevilsDictionary.Curation.Runtime.CapabilityEvidence
        "granite-development-v1" -> DevilsDictionary.Curation.Runtime.GraniteDevelopmentEvidence
        "granite-development-v2" -> DevilsDictionary.Curation.Runtime.GraniteDevelopmentEvidenceV2
      end

    with {:ok, inventory} <- dataset.inventory(frozen.packet["target"]["word"]),
         :ok <- EvidencePacket.verify(frozen, inventory, DateTime.utc_now()),
         true <- Enum.all?(frozen.packet["candidates"], &is_nil(&1["expires_at"])),
         content when is_binary(content) <- get_in(response, ["message", "content"]),
         true <- byte_size(content) <= max_bytes do
      {:ok,
       %{
         dataset_version: dataset.version(),
         dataset_hash: dataset.hash(),
         evidence_hash: frozen.hash,
         unvalidated_final_message: content,
         generation_stop: response["done_reason"],
         retention_basis:
           if(version in ["granite-development-v1", "granite-development-v2"],
             do:
               "Exact hash-pinned development inventories: attributed public-domain and government informational passages, lexical material and textual concept-description; no image pixels or expiring provider payload",
             else:
               "Exact checked-in development sources: public-domain passages and CC BY 4.0 lexical material; no expiring provider payload"
           )
       }}
    else
      _ -> {:error, :capture_not_authorized}
    end
  end

  def capture(_, _, _, _), do: {:error, :capture_not_authorized}

  def exchange(frozen, reply, config, max_bytes, version) do
    with {:ok, response} <- reply,
         {:ok, _} <- capture(frozen, response, max_bytes, version) do
      dossier = frozen.evaluation.dossier

      {:ok,
       %{
         request:
           DevilsDictionary.Curation.Runtime.Ollama.request_body(
             config,
             DevilsDictionary.Curation.Runtime.task_messages(
               frozen,
               dossier,
               config.output_contract_version,
               Map.get(frozen.evaluation, :stage)
             ),
             DevilsDictionary.Curation.Runtime.task_schema(
               frozen,
               config.output_contract_version,
               Map.get(frozen.evaluation, :stage)
             )
           ),
         captured: DevilsDictionary.Curation.Runtime.DecoderDiagnostic.capture(reply)
       }}
    else
      _ -> {:error, :capture_not_authorized}
    end
  end
end
