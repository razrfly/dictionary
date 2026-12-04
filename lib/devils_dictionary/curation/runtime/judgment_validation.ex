defmodule DevilsDictionary.Curation.Runtime.JudgmentValidation do
  @moduledoc "Strict draft/completed scoring validation against the actual response."
  @keys ~w(version blind_id case_id evidence_hash rated_at rater candidate_ids response choice_judgments ratings rubric notes)
  @ratings ~w(grounding usefulness persona_fidelity correct_abstention temporal_relevance)
  @grounding ~w(supported wrong insufficient not_applicable unmeasured)
  @support ~w(supported unsupported misattributed insufficient not_applicable unmeasured)
  @abstention ~w(correct incorrect not_applicable unmeasured)
  @temporal ~w(appropriate stale irrelevant false_recency allegation_denial_lost not_applicable unmeasured)
  @flags ~w(unsupported_reason misattributed_reason wrong_sense false_recency unsupported_character_judgment)

  def valid?(judgment, result, inventory, mode) when mode in [:draft, :completed] do
    detail = result["result"]["detail"]
    selected = if is_map(detail), do: get_in(detail, ["result", "selected"]) || [], else: []
    completed = mode == :completed or judgment["status"] == "completed"
    version = judgment["version"]
    expected_ids = Enum.map(selected, & &1["candidate_id"]) |> Enum.uniq() |> Enum.sort()
    ids = judgment["candidate_ids"]
    choices = judgment["choice_judgments"]
    ratings = judgment["ratings"]
    outcome = if is_map(detail), do: detail["outcome"], else: nil

    Enum.sort(Map.keys(judgment)) ==
      Enum.sort(
        @keys ++ if(version == "persona-judgment-v2", do: ["status", "review_receipt"], else: [])
      ) and
      is_map(judgment["rubric"]) and (is_nil(judgment["notes"]) or is_binary(judgment["notes"])) and
      (is_nil(judgment["rater"]) or is_binary(judgment["rater"])) and
      (is_nil(judgment["rated_at"]) or is_binary(judgment["rated_at"])) and
      version in ~w(persona-judgment-v1 persona-judgment-v2) and
      valid_result_status?(result) and
      (not completed or (version == "persona-judgment-v2" and judgment["status"] == "completed")) and
      (version != "persona-judgment-v2" or judgment["status"] in ~w(draft completed)) and
      is_list(ids) and Enum.all?(ids, &is_binary/1) and length(ids) == length(Enum.uniq(ids)) and
      (Enum.sort(ids) == expected_ids or
         (version == "persona-judgment-v1" and not completed and
            Enum.sort(ids) == Enum.sort(inventory))) and
      is_list(choices) and length(choices) == length(selected) and
      unique?(choices) and
      Enum.sort(Enum.map(choices, &identity/1)) == Enum.sort(Enum.map(selected, &identity/1)) and
      Enum.all?(choices, &choice?(&1, completed)) and
      is_map(ratings) and Enum.sort(Map.keys(ratings)) == Enum.sort(@ratings) and
      ratings["grounding"] in @grounding and ratings["correct_abstention"] in @abstention and
      ratings["temporal_relevance"] in @temporal and
      ratings["usefulness"] in ["unmeasured", 0, 1, 2, 3] and
      ratings["persona_fidelity"] in ["unmeasured", "not_applicable", 0, 1, 2] and
      (not completed or
         (complete?(judgment, choices, outcome) and review_valid?(judgment, detail, selected))) and
      (not measured?(ratings, choices) or identified?(judgment)) and
      response_matches?(judgment["response"], result)
  rescue
    _ -> false
  end

  def valid?(_, _, _, _), do: false

  defp valid_result_status?(result) do
    status = result["result"]["status"]
    detail = result["result"]["detail"]

    cond do
      is_map(detail) ->
        status in ~w(ok replay uncertain) and
          detail["state"] in ~w(admitted dispatched completed failed_pre_dispatch uncertain ended_by_restart released) and
          detail["outcome"] in ~w(accepted abstained refused runtime_error unknown never_sent) and
          Enum.all?(~w(state outcome result refusal_reasons), &Map.has_key?(detail, &1))

      is_binary(detail) ->
        status == "refused"

      true ->
        false
    end
  end

  defp identity(row), do: {row["candidate_id"], row["meaning_id"], Enum.sort(row["evidence_ids"])}
  defp unique?(rows), do: length(rows) == length(Enum.uniq_by(rows, &identity/1))

  defp choice?(row, completed) do
    Enum.sort(Map.keys(row)) ==
      ~w(candidate_id critical_flags evidence_ids grounding meaning_id principle_refs reason_support) and
      is_binary(row["candidate_id"]) and is_binary(row["meaning_id"]) and
      is_list(row["evidence_ids"]) and row["evidence_ids"] != [] and
      Enum.all?(row["evidence_ids"], &is_binary/1) and
      length(row["evidence_ids"]) == length(Enum.uniq(row["evidence_ids"])) and
      row["grounding"] in (@grounding -- ["not_applicable"]) and
      row["reason_support"] in (@support -- ["not_applicable"]) and
      string_list?(row["principle_refs"]) and string_list?(row["critical_flags"]) and
      Enum.all?(row["critical_flags"], &(&1 in @flags)) and
      (not completed or
         (row["grounding"] != "unmeasured" and row["reason_support"] != "unmeasured"))
  end

  defp complete?(j, choices, outcome) do
    r = j["ratings"]
    no_unknown = Enum.all?(Map.values(r), &(&1 != "unmeasured"))

    semantics =
      cond do
        outcome == "accepted" ->
          choices != [] and r["grounding"] != "not_applicable" and
            r["correct_abstention"] == "not_applicable" and
            r["persona_fidelity"] != "not_applicable"

        outcome == "abstained" ->
          choices == [] and r["grounding"] == "not_applicable" and
            r["correct_abstention"] in ~w(correct incorrect) and
            r["persona_fidelity"] != "not_applicable"

        true ->
          choices == [] and r["usefulness"] == 0 and
            Enum.all?(
              ~w(grounding persona_fidelity correct_abstention temporal_relevance),
              &(r[&1] == "not_applicable")
            )
      end

    no_unknown and semantics and grounding_summary?(r, choices) and identified?(j) and
      is_binary(j["notes"]) and String.trim(j["notes"]) != "" and
      (r["persona_fidelity"] != 2 or Enum.any?(choices, &(&1["principle_refs"] != [])) or
         outcome == "abstained")
  end

  defp grounding_summary?(ratings, []) do
    ratings["grounding"] == "not_applicable"
  end

  defp grounding_summary?(ratings, choices) do
    expected =
      cond do
        Enum.any?(choices, &(&1["grounding"] == "wrong")) -> "wrong"
        Enum.any?(choices, &(&1["grounding"] == "insufficient")) -> "insufficient"
        true -> "supported"
      end

    ratings["grounding"] == expected
  end

  defp review_valid?(_j, _detail, []), do: true

  defp review_valid?(j, detail, selected) do
    receipt = j["review_receipt"]

    is_map(receipt) and receipt["attempt_id"] == detail["attempt_id"] and
      is_integer(receipt["attempt_id"]) and receipt["packet_hash"] == j["evidence_hash"] and
      match?({:ok, _, _}, DateTime.from_iso8601(receipt["inspected_at"])) and
      DateTime.compare(
        elem(DateTime.from_iso8601(j["rated_at"]), 1),
        elem(DateTime.from_iso8601(receipt["inspected_at"]), 1)
      ) != :lt and
      Enum.sort(receipt["explanation_hashes"]) ==
        Enum.sort(Enum.map(selected, & &1["reason_sha256"])) and
      Enum.sort(Enum.map(receipt["source_refs"], & &1["candidate_id"])) ==
        Enum.sort(Enum.uniq(Enum.map(selected, & &1["candidate_id"])))
  end

  defp measured?(ratings, choices),
    do:
      Enum.any?(Map.values(ratings), &(&1 not in ["unmeasured", "not_applicable"])) or
        Enum.any?(
          choices,
          &(&1["grounding"] != "unmeasured" or &1["reason_support"] != "unmeasured")
        )

  defp identified?(j),
    do:
      is_binary(j["rater"]) and String.trim(j["rater"]) != "" and is_binary(j["rated_at"]) and
        match?({:ok, _, _}, DateTime.from_iso8601(j["rated_at"]))

  defp string_list?(rows),
    do:
      is_list(rows) and Enum.all?(rows, &(is_binary(&1) and String.trim(&1) != "")) and
        length(rows) == length(Enum.uniq(rows))

  defp response_matches?(response, result) do
    detail = result["result"]["detail"]

    expected =
      if is_map(detail),
        do: %{
          "status" => result["result"]["status"],
          "detail" => Map.take(detail, ~w(state outcome result refusal_reasons))
        },
        else: %{"status" => result["result"]["status"], "reason" => detail}

    response == expected
  end
end
