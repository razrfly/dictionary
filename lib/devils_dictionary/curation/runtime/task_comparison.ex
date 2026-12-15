defmodule DevilsDictionary.Curation.Runtime.TaskComparison do
  @moduledoc "Complete-case control/staged execution. Caller supplies the guarded first-call function."
  def run_arm("A", call) do
    timed(fn ->
      row = call.("A", nil)
      %{stages: [row], status: status(row), output: if(valid?(row), do: row.output, else: nil)}
    end)
  end

  def run_arm("B", call) do
    timed(fn ->
      first = call.("B1", %{"kind" => "nominate"})

      cond do
        not valid?(first) ->
          %{
            stages: [first],
            status: "failed_stage_1",
            output: nil,
            skipped_stage_2: "invalid first stage"
          }

        first.output["selected"] == [] ->
          %{
            stages: [first],
            status: "abstained",
            output: first.output,
            skipped_stage_2: "valid first-stage abstention"
          }

        true ->
          second =
            call.("B2", %{
              "kind" => "explain",
              "nomination" => first.output,
              "parent_attempt_id" => first.receipt.attempt_id
            })

          %{
            stages: [first, second],
            status: if(valid?(second), do: status(second), else: "failed_stage_2"),
            output: if(valid?(second), do: second.output, else: nil)
          }
      end
    end)
  end

  defp valid?(%{receipt: %{state: :completed, outcome: outcome}, output: output})
       when outcome in [:accepted, :abstained] and is_map(output), do: true

  defp valid?(_), do: false
  defp status(row), do: if(valid?(row), do: Atom.to_string(row.receipt.outcome), else: "failed")

  defp timed(fun) do
    start = System.monotonic_time(:millisecond)
    result = fun.()
    Map.put(result, :total_wall_ms, System.monotonic_time(:millisecond) - start)
  end
end
