defmodule DevilsDictionary.Curation.Runtime.BlindReviewTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.BlindReview

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "blind-review-v2-#{Base.encode16(:crypto.strong_rand_bytes(12), case: :lower)}"
      )

    output = %{
      "decision" => "select",
      "selected" => [%{"reason" => "A complete unchanged reason."}]
    }

    cases = [
      %{
        "case_id" => "C1",
        "word" => "example",
        "persona" => "test",
        "evidence" => [%{"text" => "Exact evidence."}],
        "private_case_path" => "DO_NOT_EXPORT",
        "outputs" => [
          %{
            "arm" => "control",
            "status" => "accepted",
            "config" => "DO_NOT_EXPORT",
            "latency" => 99,
            "output" => output
          },
          %{"arm" => "staged", "status" => "failed_stage_2", "stages" => 2, "output" => output}
        ]
      }
    ]

    {:ok, receipt} = BlindReview.prepare(root, cases, String.duplicate("n", 32))
    review = File.read!(receipt.review_path) |> Jason.decode!()

    ratings = %{
      "assessment_kind" => "ai_assisted",
      "review_access" => "packet_only",
      "rater" => "test-reviewer",
      "rated_at" => DateTime.to_iso8601(DateTime.utc_now()),
      "assistance" => ["AI-assisted"],
      "outputs" =>
        for(
          c <- review["cases"],
          o <- c["outputs"],
          do: %{
            "case_id" => c["case_id"],
            "blind" => o["blind"],
            "reasons" => Enum.map(o["reason_ids"], &%{"reason_id" => &1, "support" => "unsure"}),
            "usefulness" => if(o["status"] == "accepted", do: 2, else: 0),
            "fidelity" => "unsure",
            "abstention" => nil,
            "attribution" => "unsure",
            "genre" => "unsure",
            "uncertainty" => "unsure"
          }
        )
    }

    %{root: root, receipt: receipt, review: review, ratings: ratings, output: output}
  end

  test "review export contains unchanged outputs but no arm metadata, paths, timing or stage count",
       c do
    json = File.read!(c.receipt.review_path)

    for key <- ~w(arm config latency stages private_case_path DO_NOT_EXPORT control staged),
        do: refute(json =~ key)

    assert Enum.all?(hd(c.review["cases"])["outputs"], &(&1["unchanged_output"] == c.output))
    refute Map.has_key?(c.receipt, :mapping)
    assert {:error, :ratings_not_sealed_or_changed} = BlindReview.reveal(c.root)
  end

  test "all reasons and outputs must be rated before reveal; unsure is retained", c do
    assert {:error, _} = BlindReview.seal(c.root, Map.put(c.ratings, "outputs", []))

    assert {:error, _} =
             BlindReview.seal(c.root, put_in(c.ratings, ["outputs", Access.at(0), "reasons"], []))

    assert {:ok, seal} = BlindReview.seal(c.root, c.ratings)
    assert seal["blinding_attested"]
    assert {:ok, %{mapping: mapping}} = BlindReview.reveal(c.root)
    assert length(mapping) == 2
    assert_raise File.Error, fn -> BlindReview.seal(c.root, c.ratings) end
  end

  test "declared execution/status exposure cannot be passed off as blinded or human", c do
    :ok = BlindReview.expose(c.root, "Executor saw arm-labelled statuses")
    assert {:error, _} = BlindReview.seal(c.root, c.ratings)

    human =
      c.ratings |> Map.put("assessment_kind", "independent_human") |> Map.put("assistance", [])

    assert {:error, _} = BlindReview.seal(c.root, human)

    exposed =
      c.ratings
      |> Map.put("assessment_kind", "ai_assisted_exposed")
      |> Map.put("review_access", "raw_or_status_exposed")

    assert {:ok, %{"blinding_attested" => false}} = BlindReview.seal(c.root, exposed)
    assert {:ok, %{blinding_attested: false}} = BlindReview.reveal(c.root)
  end

  test "exposure labels cannot attest blinding and malformed reasons fail closed", c do
    bad = c.ratings |> Map.put("assessment_kind", "ai_assisted_exposed")
    assert {:error, _} = BlindReview.seal(c.root, bad)
    malformed = put_in(c.ratings, ["outputs", Access.at(0), "reasons"], ["not a rating object"])
    assert {:error, _} = BlindReview.seal(c.root, malformed)

    exposed =
      c.ratings
      |> Map.put("assessment_kind", "human_exposed")
      |> Map.put("review_access", "raw_or_status_exposed")
      |> Map.put("assistance", [])

    assert {:ok, %{"blinding_attested" => false, "qualification_ready" => false}} =
             BlindReview.seal(c.root, exposed)
  end

  test "malformed refused first output is exported unchanged rather than crashing", c do
    root = c.root <> "-invalid"
    bad = %{"decision" => "select", "selected" => "malformed"}

    cases = [
      %{
        "case_id" => "C1",
        "outputs" => [
          %{"arm" => "A", "status" => "refused", "output" => bad},
          %{"arm" => "B", "status" => "not_run", "output" => nil}
        ]
      }
    ]

    assert {:ok, receipt} = BlindReview.prepare(root, cases, String.duplicate("n", 32))
    review = File.read!(receipt.review_path) |> Jason.decode!()

    assert Enum.any?(
             hd(review["cases"])["outputs"],
             &(&1["unchanged_output"] == bad and &1["status"] == "refused_or_incomplete")
           )
  end

  test "tampered ratings or post-seal exposure block reveal", c do
    assert {:ok, _} = BlindReview.seal(c.root, c.ratings)
    :ok = BlindReview.expose(c.root, "Late exposure")
    assert {:error, _} = BlindReview.reveal(c.root)
  end

  test "review and initial ratings hashes are enforced", c do
    assert {:ok, _} = BlindReview.seal(c.root, c.ratings)
    File.write!(Path.join(c.root, "initial-ratings.json"), "{}")
    assert {:error, _} = BlindReview.reveal(c.root)
  end

  test "a good fragment cannot give a refused output nonzero usefulness", c do
    i = Enum.find_index(c.ratings["outputs"], &(&1["usefulness"] == 0))

    assert {:error, _} =
             BlindReview.seal(
               c.root,
               put_in(c.ratings, ["outputs", Access.at(i), "usefulness"], 3)
             )
  end
end
