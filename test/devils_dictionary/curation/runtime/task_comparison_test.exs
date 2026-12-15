defmodule DevilsDictionary.Curation.Runtime.TaskComparisonTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.TaskComparison

  test "failed first stage remains failed and stage two is never called" do
    result =
      TaskComparison.run_arm("B", fn "B1", _ ->
        %{
          receipt: %{state: :completed, outcome: :refused},
          output: %{"decision" => "abstain", "selected" => []}
        }
      end)

    assert result.status == "failed_stage_1"
    assert result.output == nil
    assert length(result.stages) == 1
  end

  test "genuine abstention needs no explanation but remains an abstention" do
    result =
      TaskComparison.run_arm("B", fn "B1", _ ->
        %{
          receipt: %{state: :completed, outcome: :abstained},
          output: %{"decision" => "abstain", "selected" => []}
        }
      end)

    assert result.status == "abstained"
    assert length(result.stages) == 1
  end

  test "stage two receives exact first commitments and cannot rescue its own failure" do
    output = %{"decision" => "select", "selected" => [%{"candidate_id" => "exact"}]}

    result =
      TaskComparison.run_arm("B", fn
        "B1", _ ->
          %{receipt: %{state: :completed, outcome: :accepted, attempt_id: 7}, output: output}

        "B2", stage ->
          assert stage["nomination"] == output
          assert stage["parent_attempt_id"] == 7
          %{receipt: %{state: :completed, outcome: :refused}, output: output}
      end)

    assert result.status == "failed_stage_2"
    assert result.output == nil
    assert length(result.stages) == 2
  end
end
