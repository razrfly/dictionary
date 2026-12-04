defmodule DevilsDictionary.Curation.EvidenceSelection do
  @moduledoc """
  Structural evidence-selection contract for later ballots. It labels an
  interpretation, never writes a factual claim and is not a semantic verifier.
  """
  alias DevilsDictionary.Curation.Runtime.EvidencePacket

  def schema do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["decision", "selected"],
      "properties" => %{
        "decision" => %{"enum" => ["select", "abstain"]},
        "selected" => %{
          "type" => "array",
          "maxItems" => 24,
          "items" => %{
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["candidate_id", "meaning_id", "evidence_ids", "relation", "reason"],
            "properties" => %{
              "candidate_id" => %{"type" => "string"},
              "meaning_id" => %{"type" => "string"},
              "evidence_ids" => %{
                "type" => "array",
                "minItems" => 1,
                "uniqueItems" => true,
                "items" => %{"type" => "string"}
              },
              "relation" => %{"enum" => ["literal", "reported_event", "editorial_analogy"]},
              "reason" => %{"type" => "string", "minLength" => 1, "maxLength" => 200}
            }
          }
        }
      }
    }
  end

  def validate(output, frozen, inventory, now) do
    with :ok <- EvidencePacket.verify(frozen, inventory, now),
         true <- shape?(output),
         true <- output["decision"] == "abstain" == (output["selected"] == []),
         selected = output["selected"],
         true <-
           length(Enum.uniq_by(selected, &{&1["candidate_id"], &1["meaning_id"]})) ==
             length(selected),
         {:ok, labelled} <- label(selected, frozen.packet["candidates"]) do
      {:ok, labelled}
    else
      {:error, :packet_stale} = stale -> stale
      _ -> {:error, :invalid_selection}
    end
  end

  defp shape?(%{"decision" => decision, "selected" => rows} = output) when is_list(rows) do
    Map.keys(output) |> Enum.sort() == ~w(decision selected) and decision in ["select", "abstain"] and
      length(rows) <= 24 and Enum.all?(rows, &choice?/1)
  end

  defp shape?(_), do: false

  defp choice?(
         %{
           "candidate_id" => c,
           "meaning_id" => m,
           "evidence_ids" => ids,
           "relation" => relation,
           "reason" => reason
         } = row
       ) do
    Enum.sort(Map.keys(row)) == ~w(candidate_id evidence_ids meaning_id reason relation) and
      is_binary(c) and is_binary(m) and is_list(ids) and ids != [] and
      Enum.all?(ids, &is_binary/1) and length(Enum.uniq(ids)) == length(ids) and
      relation in ~w(literal reported_event editorial_analogy) and is_binary(reason) and
      String.length(String.trim(reason)) in 1..200
  end

  defp choice?(_), do: false

  defp label(selected, candidates) do
    candidates = Map.new(candidates, &{&1["candidate_id"], &1})

    Enum.reduce_while(selected, {:ok, []}, fn choice, {:ok, acc} ->
      candidate = candidates[choice["candidate_id"]]
      ids = if candidate, do: Enum.map(candidate["spans"], & &1["evidence_id"]), else: []

      relation_ok =
        candidate && (choice["relation"] != "reported_event" or candidate["kind"] == "news")

      if relation_ok && choice["meaning_id"] in candidate["meaning_ids"] &&
           Enum.all?(choice["evidence_ids"], &(&1 in ids)) do
        item =
          Map.merge(choice, %{
            "attribution" => candidate["attribution"],
            "source_url" => candidate["source_url"],
            "assertion_type" =>
              if(choice["relation"] == "editorial_analogy",
                do: "labelled_editorial_interpretation",
                else: "attributed_source_evidence"
              )
          })

        {:cont, {:ok, acc ++ [item]}}
      else
        {:halt, {:error, :invalid_selection}}
      end
    end)
  end
end
