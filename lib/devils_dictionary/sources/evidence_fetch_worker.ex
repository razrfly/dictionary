defmodule DevilsDictionary.Sources.EvidenceFetchWorker do
  use Oban.Worker,
    queue: :discovery,
    max_attempts: 1,
    unique: [period: 60, fields: [:args], states: [:available, :scheduled, :executing]]

  @impl true
  def perform(%Oban.Job{args: %{"fetch_id" => id, "generation" => generation}}) do
    DevilsDictionary.Sources.EvidenceLifecycle.perform(id, generation)
    :ok
  end
end
