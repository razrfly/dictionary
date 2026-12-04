defmodule DevilsDictionary.Curation.Runtime.DevelopmentCapture do
  @moduledoc """
  Opt-in final-message capture for the exact non-expiring development dataset.
  Includes invalid/truncated final output, never hidden reasoning or raw responses.
  Cannot authorize another provider, payload, expiry or caller-labelled license.
  """
  alias DevilsDictionary.Curation.Runtime.{DevelopmentEvidence, RepairEvidence, EvidencePacket}

  def capture(frozen, response, max_bytes),
    do: capture(frozen, response, max_bytes, DevelopmentEvidence.version())

  def capture(frozen, response, max_bytes, version)
      when version in ["source-faithful-development-v1", "source-faithful-development-v2"] do
    dataset =
      if version == "source-faithful-development-v1",
        do: DevelopmentEvidence,
        else: RepairEvidence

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
           "Exact checked-in development sources: public-domain passages and CC BY 4.0 lexical material; no expiring provider payload"
       }}
    else
      _ -> {:error, :capture_not_authorized}
    end
  end

  def capture(_, _, _, _), do: {:error, :capture_not_authorized}
end
