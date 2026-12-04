defmodule DevilsDictionary.Curation.Runtime.EvaluationCohortsTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.EvaluationCohorts, as: C

  defp groups,
    do: %{development: ["war"], qualification_holdout: ["mercy"], panel_holdout: ["hospitality"]}

  test "separate hashed cohort roles validate membership without relabeling" do
    assert {:ok, registry} = C.declare(groups(), ["war", "love"])
    assert {:ok, dev} = C.label(registry, "development", ["war"])
    assert C.valid_label?(dev, [%{"word" => "war"}])
    refute C.valid_label?(Map.put(dev, "role", "qualification_holdout"), [%{"word" => "war"}])
    assert {:ok, panel} = C.label(registry, "panel_holdout", ["hospitality"])
    refute C.valid_label?(panel, [%{"word" => "hospitality"}])
    refute C.valid_label?(dev, [%{"word" => "mercy"}])
  end

  test "duplicate normalized words, overlapping roles and consumed holdouts are refused" do
    for groups <- [
          Map.put(groups(), :qualification_holdout, [" WAR "]),
          Map.put(groups(), :development, ["war", "WAR"]),
          Map.put(groups(), :panel_holdout, ["love"])
        ] do
      assert {:error, _} = C.declare(groups, ["war", "love"])
    end

    assert {:ok, r} = C.declare(groups())
    bad = put_in(r, ["groups", "qualification_holdout"], ["war"])
    assert {:error, _} = C.label(bad, "development", ["war"])
  end
end
