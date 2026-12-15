defmodule DevilsDictionary.Curation.FactCoverage do
  @moduledoc """
  Development-only v18 and v19. Check lexical evidence coverage before accepting prose.
  This cannot certify entailment, attribution or editorial merit.
  """
  @roles ~w(detail claim reply measurement qualification perspective consequence)
  @speaker ~r/^\s*([\p{Lu}][\p{Lu}'’-]{2,})[.:]\s/u
  @claim ~r/\b(?:accus(?:ed|es|ation|ations)|alleg(?:ed|es|ation|ations))\b/iu
  @denial ~r/\b(?:den(?:y|ied|ies|ial)|no prior knowledge|took no part|not involved)\b/iu
  @measurement ~r/\b(\d[\d,]*(?:\.\d+)?)\s+([\p{L}]+(?:[-‐‑][\p{L}]+)*)\s+(?:is\s+)?accurate to within\s+(\w+(?:\.\d+)?)\s*(?:percent\b|%)/iu

  def schema(%{"oneOf" => [select, abstain]}) do
    path = ["properties", "selected", "items", "oneOf"]

    select =
      update_in(
        select,
        path,
        &Enum.map(&1, fn choice ->
          fact = %{
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["role", "anchor"],
            "properties" => %{
              "role" => %{"enum" => @roles},
              "anchor" => %{"type" => "string", "minLength" => 1, "maxLength" => 72}
            }
          }

          # One anchor per citation, in evidence_ids order. No second ID copy.
          limit = get_in(choice, ["properties", "evidence_ids", "maxItems"])
          facts = %{"type" => "array", "items" => fact, "minItems" => 1, "maxItems" => limit}
          properties = Map.put(choice["properties"], "facts", facts)

          %{
            choice
            | "properties" => properties,
              "required" => List.insert_at(choice["required"], -2, "facts")
          }
        end)
      )

    %{"oneOf" => [select, abstain]}
  end

  def schema(empty), do: empty

  # Strip temporary generation fields only for the v17 validation pass. Do
  # not write source excerpts into attempt results or the public reason.
  def projected(%{"selected" => items} = output) when is_list(items) do
    Map.put(
      output,
      "selected",
      Enum.map(items, fn
        x when is_map(x) -> Map.delete(x, "facts")
        x -> x
      end)
    )
  end

  def projected(other), do: other

  # Called only after v17 has verified references, eligibility and shape.
  def diagnostics(output, frozen) do
    by_id = Map.new(frozen.packet["candidates"], &{&1["candidate_id"], &1["spans"]})

    Enum.flat_map(output["selected"], fn row ->
      spans = Map.fetch!(by_id, row["candidate_id"])
      indexed = Map.new(spans, &{&1["evidence_id"], &1["text"]})
      cited = Enum.map(row["evidence_ids"], &Map.fetch!(indexed, &1))
      reason = normalized(row["reason"])
      facts = row["facts"]

      cond do
        not is_list(facts) or length(facts) != length(cited) -> ["fact_count"]
        not Enum.all?(Enum.zip(facts, cited), &valid_anchor?(&1, reason)) -> ["fact_anchor"]
        true -> coverage(Enum.map(spans, & &1["text"]), cited, reason)
      end
    end)
    |> Enum.uniq()
  end

  @doc "Resolve validated IDs from the frozen packet for private review only."
  def citations(rows, frozen) do
    index = Map.new(frozen.packet["candidates"], &{&1["candidate_id"], &1})

    Enum.map(rows, fn row ->
      candidate = Map.fetch!(index, row["candidate_id"])
      spans = Map.new(candidate["spans"], &{&1["evidence_id"], &1})

      candidate
      |> Map.take(~w(candidate_id attribution source source_url source_genre published_at))
      |> Map.put("spans", Enum.map(row["evidence_ids"], &Map.fetch!(spans, &1)))
    end)
  end

  # Run after v17 has checked shape, eligibility, references and quotations.
  def citation_checks(rows, frozen) do
    sources = Map.new(frozen.packet["candidates"], &{&1["candidate_id"], &1["spans"]})

    Enum.zip(rows, citations(rows, frozen))
    |> Enum.flat_map(fn {row, ref} ->
      all = Enum.map(Map.fetch!(sources, ref["candidate_id"]), & &1["text"])
      cited = Enum.map(ref["spans"], & &1["text"])
      reason = normalized(row["reason"])
      coverage(all, cited, reason) ++ report_checks(ref, all, reason)
    end)
    |> Enum.uniq()
  end

  defp report_checks(%{"published_at" => <<year::binary-size(4), "-", _::binary>>}, all, reason) do
    if Enum.any?(all, &Regex.match?(@measurement, &1)) do
      for {missing, code} <- [
            {not contains?(reason, year), "missing_report_year"},
            {not Regex.match?(
               ~r/\b(report(?:s|ed)?|according to|published|announced)\b/u,
               reason
             ), "missing_report_attribution"}
          ],
          missing,
          do: code
    else
      []
    end
  end

  defp report_checks(_, _, _), do: []

  defp valid_anchor?({%{"role" => role, "anchor" => text} = fact, source}, reason)
       when map_size(fact) == 2 and role in @roles and is_binary(text) do
    anchor = normalized(text)

    length(String.codepoints(text)) in 1..72 and Regex.match?(~r/[\p{L}\d]/u, anchor) and
      contains?(normalized(source), anchor) and contains?(reason, anchor)
  end

  defp valid_anchor?(_, _), do: false

  defp normalized(s), do: s |> String.downcase() |> String.replace(~r/\s+/u, " ") |> String.trim()

  defp contains?(s, phrase),
    do:
      Regex.match?(
        Regex.compile!(
          "(?<![\\p{L}\\p{N}])" <> Regex.escape(phrase) <> "(?![\\p{L}\\p{N}])",
          "u"
        ),
        s
      )

  defp coverage(spans, cited, reason) do
    speakers = for s <- spans, [_, name] <- [Regex.run(@speaker, s)], do: {s, normalized(name)}

    missing_voice =
      length(Enum.uniq_by(speakers, &elem(&1, 1))) > 1 and
        Enum.any?(speakers, fn {s, name} -> s not in cited or not contains?(reason, name) end)

    dispute =
      Enum.any?(spans, &Regex.match?(@claim, &1)) and Enum.any?(spans, &Regex.match?(@denial, &1))

    missing_side =
      dispute and
        Enum.any?([@claim, @denial], fn re ->
          not Regex.match?(re, reason) or not Enum.any?(cited, &Regex.match?(re, &1))
        end)

    missing_measurement =
      Enum.any?(spans, fn s ->
        Enum.any?(Regex.scan(@measurement, s), fn [_, value, unit, tolerance] ->
          s not in cited or not measured?(reason, value, unit, tolerance)
        end)
      end)

    for {true, code} <- [
          {missing_voice, "missing_speaker"},
          {missing_side, "missing_dispute_side"},
          {missing_measurement, "missing_measurement_or_precision"}
        ],
        do: code
  end

  defp measured?(reason, value, unit, tolerance) do
    digits = fn s -> String.replace(s, ~r/(?<=\d),(?=\d{3}\b)/u, "") end
    n = normalized(tolerance)

    alternatives =
      Enum.with_index(~w(zero one two three four five six seven eight nine ten))
      |> Enum.find_value([n], fn {w, i} -> if n in [w, to_string(i)], do: [w, to_string(i)] end)

    s = digits.(reason)

    contains?(s, digits.(value) <> " " <> normalized(unit)) and
      Enum.any?(alternatives, fn amount ->
        Regex.match?(
          Regex.compile!(
            "(?:within |± ?|\\+/- ?)" <> Regex.escape(amount) <> " ?(?:%|percent\\b)",
            "u"
          ),
          s
        )
      end)
  end
end
