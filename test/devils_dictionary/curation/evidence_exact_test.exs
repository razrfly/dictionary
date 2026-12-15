defmodule DevilsDictionary.Curation.EvidenceExactTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Evidence

  test "exact new projection refuses the observed clipping class while legacy stays frozen" do
    attrs = %{"revision" => %{"id" => "fixture"}}
    payload = %{"text" => String.duplicate("x", 601)}

    assert {:error, :missing_or_oversized_exact_passage} =
             Evidence.project_exact(attrs, payload, [["text"]])

    assert String.length(hd(Evidence.project(attrs, payload, [["text"]])["spans"])["text"]) == 600

    for n <- [1, 599, 600] do
      source = String.duplicate("é", n)
      assert {:ok, item} = Evidence.project_exact(attrs, %{"text" => source}, [["text"]])
      assert hd(item["spans"])["text"] == source
    end

    assert {:error, :invalid_exact_paths} = Evidence.project_exact(attrs, %{}, [])

    assert {:error, :invalid_exact_paths} =
             Evidence.project_exact(attrs, %{}, [["a"], ["b"], ["c"]])

    assert {:error, :missing_or_oversized_exact_passage} =
             Evidence.project_exact(attrs, %{}, [["missing"]])
  end
end
