defmodule DevilsDictionary.Curation.Runtime.DevelopmentCapture do
  @moduledoc """
  Opt-in final-message capture for the exact non-expiring development dataset.
  Includes invalid/truncated final output, never hidden reasoning or raw responses.
  Cannot authorize another provider, payload, expiry or caller-labelled license.
  """
  alias DevilsDictionary.Curation.Runtime.{DevelopmentEvidence, EvidencePacket}

  def capture(frozen, response, max_bytes) do
    with {:ok, inventory} <- DevelopmentEvidence.inventory(frozen.packet["target"]["word"]),
         :ok <- EvidencePacket.verify(frozen, inventory, DateTime.utc_now()),
         true <- Enum.all?(frozen.packet["candidates"], &is_nil(&1["expires_at"])),
         content when is_binary(content) <- get_in(response, ["message", "content"]),
         true <- byte_size(content) <= max_bytes do
      {:ok,
       %{
         dataset_version: DevelopmentEvidence.version(),
         dataset_hash: DevelopmentEvidence.hash(),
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
end
