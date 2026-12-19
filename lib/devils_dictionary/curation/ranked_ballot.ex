defmodule DevilsDictionary.Curation.RankedBallot do
  @moduledoc """
  Private ranked shortlist. One packet-local reference binds a candidate,
  one meaning and all spans. Disputed claims require separate human review.
  """
  @dispute ~r/\b(accus\w*|alleg\w*|denied|denies|denial|suspect\w*|charg(?:e[ds]?|ing)|indict\w*|under investigation)\b/iu
  @misconduct ~r/\b(corrupt\w*|guilty|criminal\w*|stole|loot\w*|abuse\w*|embezzl\w*|fraud\w*|brib\w*|wrongdoing|protect(?:ed|s|ing) allies)\b/iu
  @current ~r/\b(today|modern|current\w*|contemporary|recent\w*|nowadays|present.day)\b/iu
  defp text(item), do: Enum.map_join(item["spans"], " ", & &1["text"])
  def disputed?(item), do: Regex.match?(@dispute, text(item))

  defp relation(item) do
    cond do
      item["kind"] == "news" -> "reported_event"
      Regex.match?(~r/\bbrand nepotism\b/iu, text(item)) -> "editorial_analogy"
      true -> "literal"
    end
  end

  defp refs(%{packet: packet}), do: refs(packet)

  defp refs(packet) do
    for {item, i} <- Enum.with_index(packet["candidates"], 1),
        not disputed?(item),
        {meaning, j} <- Enum.with_index(item["meaning_ids"], 1),
        into: %{} do
      {"C#{i}M#{j}", {item, meaning}}
    end
  end

  def schema(packet) do
    keys = Map.keys(refs(packet)) |> Enum.sort()

    pick = %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["ref", "why"],
      "properties" => %{
        "ref" => %{"enum" => keys},
        "why" => %{"type" => "string", "minLength" => 4, "maxLength" => 180}
      }
    }

    list = %{"type" => "array", "maxItems" => min(4, length(keys))}
    list = if keys == [], do: list, else: Map.put(list, "items", pick)

    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["ranked"],
      "properties" => %{"ranked" => list}
    }
  end

  def guide([system, user]) do
    packet = Jason.decode!(user.content)

    choices =
      for {key, {item, meaning}} <- Enum.sort(refs(packet)) do
        %{"ref" => key, "meaning" => meaning, "relation" => relation(item), "passage" => item}
      end

    instruction = """
    Return ranked, an ordered array of zero to four distinct choices, strongest first.
    Each ref binds one meaning and cites every span in that passage. Use a ref only once.
    Choose just one clear ordinary definition. Prefer a natural example and one or two
    genuinely different applications if justified. Omit redundant items. Empty means abstain.
    For why, explain the specific editorial value in one complete sentence under 100 characters.
    Do not copy quotations or invent dates, motives, statistics, wrongdoing or people.
    Respect each supplied relation. For news name The Guardian and describe only the reported
    perception or concern. For figurative usage explicitly say analogy or metaphor and
    respect the historical date. Do not vote on the lead or fill a quota.
    """

    [
      %{system | content: system.content <> "\n" <> instruction},
      %{user | content: Jason.encode!(Map.put(packet, "candidates", choices), escape: :html_safe)}
    ]
  end

  def supported?(item, why), do: attribution(item, why) == :ok

  defp attribution(item, why) do
    source =
      text(item) <> " " <> (item["attribution"] || "") <> " " <> (item["published_at"] || "")

    cond do
      disputed?(item) or Regex.match?(@misconduct, why) or Regex.match?(@dispute, why) ->
        {:error, "disputed_claim"}

      Regex.match?(~r/\b(Chen|Shanghai|politburo)\b/iu, why) ->
        {:error, "quarantined_entity"}

      Enum.any?(Regex.scan(~r/\d+%?/, why), fn [n] -> [n] not in Regex.scan(~r/\d+%?/, source) end) ->
        {:error, "unsupported_number"}

      item["kind"] == "quotation" and Regex.match?(@current, why) ->
        {:error, "historical_date_conflict"}

      item["kind"] != "news" and Regex.match?(~r/\bGuardian\b/iu, why) ->
        {:error, "wrong_source"}

      Regex.match?(~r/\b(proves?|confirms?|establishes?|demonstrates? conclusively)\b/iu, why) and
          item["kind"] == "news" ->
        {:error, "overstated_news"}

      relation(item) == "editorial_analogy" and
          not Regex.match?(~r/\b(analog\w*|metaphor\w*|figurative\w*)\b/iu, why) ->
        {:error, "missing_analogy_label"}

      item["kind"] == "news" and not Regex.match?(~r/\bGuardian\b/iu, why) ->
        {:error, "missing_news_source"}

      item["kind"] == "news" and
          not Regex.match?(
            ~r/\b(perce\w*|opinion\w*|view\w*|attitude\w*|concern\w*|survey\w*|debate\w*|issue\w*|discuss\w*|worr\w*|sentiment\w*)\b/iu,
            why
          ) ->
        {:error, "missing_opinion_context"}

      true ->
        :ok
    end
  end

  def expand(output, frozen) do
    case inspect_ranking(output, frozen) do
      {:ok, _} = ok -> ok
      _ -> {:error, :invalid_selection}
    end
  end

  # Only bounded positions and fixed codes can enter the refusal journal.
  def inspect_ranking(%{"ranked" => picks} = output, frozen)
      when map_size(output) == 1 and is_list(picks) and length(picks) <= 4 do
    options = refs(frozen)

    {rows, issues} =
      for {pick, index} <- Enum.with_index(picks, 1), reduce: {[], []} do
        {rows, issues} ->
          case choice(pick, options, rows) do
            {:ok, row} -> {rows ++ [row], issues}
            {:error, code} -> {rows, issues ++ ["rank_#{index}_#{code}"]}
          end
      end

    if issues == [], do: finish(rows), else: {:error, issues}
  end

  def inspect_ranking(_, _), do: {:error, ["invalid_ranked_shape_or_limit"]}

  defp choice(%{"ref" => ref, "why" => why} = pick, options, rows)
       when map_size(pick) == 2 and is_binary(why) do
    with {item, meaning} when is_map(item) <- Map.get(options, ref),
         :ok <-
           if(length(String.to_charlist(why)) in 4..179 and length(String.split(why)) >= 3,
             do: :ok,
             else: {:error, "reason_length"}
           ),
         :ok <- attribution(item, why),
         false <- Enum.any?(rows, &(&1["candidate_id"] == item["candidate_id"])) do
      {:ok,
       %{
         "candidate_id" => item["candidate_id"],
         "meaning_id" => meaning,
         "reason" => why,
         "relation" => relation(item),
         "evidence_ids" => Enum.map(item["spans"], & &1["evidence_id"])
       }}
    else
      nil -> {:error, "unknown_or_excluded_ref"}
      true -> {:error, "duplicate_candidate"}
      {:error, _} = error -> error
    end
  end

  defp choice(_, _, _), do: {:error, "invalid_choice_shape"}

  defp finish(rows),
    do: {:ok, %{"decision" => if(rows == [], do: "abstain", else: "select"), "selected" => rows}}
end
