defmodule DevilsDictionary.PrivatePanel.Benchmark do
  @moduledoc """
  One matched development run. External reviewers supply optional scores by
  persona or "Panel". Binary metrics are 0/1, fidelity is 0..2. Missing scores
  have zero observations. Worker memory is a snapshot, not model peak RSS.
  """
  def report(run, ratings \\ %{}) do
    rows =
      for b <- run.ballots do
        ids = for %{decision: :yes, id: id} <- b.votes, do: id

        %{
          persona: b.persona,
          dossier: b.dossier.hash,
          model: b.model,
          packet: b.packet,
          slate: ids,
          candidates: length(b.votes),
          abstentions: Enum.count(b.votes, &(&1.decision == :abstain)),
          retained: Enum.count(run.selected, &(&1.id in ids)),
          latency_us: b.latency_us,
          worker_bytes: b.worker_bytes,
          scores: scores(ratings, b.persona)
        }
      end

    %{
      case_id:
        cond do
          run.packet[:fresh] -> "nepotism-fresh-v1"
          run.packet[:mode] == :offline -> "nepotism-offline-v1"
          true -> "nepotism-v1"
        end,
      seats: rows,
      panel: scores(ratings, "Panel"),
      distinct_slates: length(Enum.uniq_by(rows, & &1.slate)),
      proposed: Enum.sum(Enum.map(rows, &length(&1.slate))),
      candidates: length(run.packet.sources),
      gaps: run.packet.gaps,
      accepted: length(run.selected),
      latency_us: run.elapsed_us,
      simulated_units: 5,
      inference_usd: 0,
      swap: nil
    }
  end

  defp scores(ratings, key) do
    for metric <- [:usefulness, :factual_support, :persona_fidelity, :human_acceptance],
        into: %{} do
      max_score = if metric == :persona_fidelity, do: 2, else: 1

      score =
        case get_in(ratings, [key, metric]) do
          nil -> %{value: nil, n: 0}
          n when is_integer(n) and n >= 0 and n <= max_score -> %{value: n, n: 1}
          _ -> raise ArgumentError, "invalid score for #{metric}"
        end

      {metric, score}
    end
  end
end
