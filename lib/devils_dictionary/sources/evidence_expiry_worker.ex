defmodule DevilsDictionary.Sources.EvidenceExpiryWorker do
  @moduledoc "Scheduled physical expiry of disposable crowd passages; metadata receipts survive."
  use Oban.Worker, queue: :discovery, max_attempts: 5
  @impl true
  def perform(%Oban.Job{}) do
    DevilsDictionary.Sources.EvidenceLifecycle.cleanup()
    :ok
  end
end
