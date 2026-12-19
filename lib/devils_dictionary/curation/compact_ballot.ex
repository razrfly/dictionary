defmodule DevilsDictionary.Curation.CompactBallot do
  @moduledoc """
  Private pilot-v2 wire format. Each required key addresses exactly one
  candidate in packet order. Its passage includes all supplied spans.
  A null value omits the item. All nulls constitute an abstention.
  """
  @limit 120
  defp entries(%{packet: packet}), do: entries(packet)

  defp entries(packet),
    do: Enum.with_index(packet["candidates"], 1) |> Enum.map(fn {item, i} -> {"C#{i}", item} end)

  defp senses(item),
    do: item["meaning_ids"] |> Enum.with_index(1) |> Map.new(fn {id, i} -> {"M#{i}", id} end)

  defp relations(%{"kind" => "news"}), do: ~w(literal reported_event editorial_analogy)
  defp relations(_), do: ~w(literal editorial_analogy)

  defp object(props),
    do: %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => Enum.sort(Map.keys(props)),
      "properties" => props
    }

  def schema(packet) do
    entries(packet)
    |> Map.new(fn {key, item} ->
      pick =
        object(%{
          "sense" => %{"enum" => Map.keys(senses(item))},
          "relation" => %{"enum" => relations(item)},
          "why" => %{"type" => "string", "minLength" => 4, "maxLength" => @limit}
        })

      {key, %{"oneOf" => [%{"type" => "null"}, pick]}}
    end)
    |> object()
  end

  def guide([system, user]) do
    packet = Jason.decode!(user.content)

    items =
      for {key, item} <- entries(packet),
          do: Map.merge(item, %{"slot" => key, "senses" => senses(item)})

    instruction = """
    Return a single JSON object with every slot C1, C2, etc. in order.
    Use null to skip a slot. All null means abstain. Select at most six.
    For each selection use its local sense key (M1 etc.), relation and why.
    The slot cites the complete passage including all its spans. Do not copy IDs.
    Give one short complete sentence ending in a period, at most 120 characters.
    Explain what this passage adds through your lens. Do not repeat the headline.
    Prefer a common meaning, matching example, illuminating quotations and relevant
    recent usage. Avoid duplicates and product names. Preserve attribution, uncertainty
    and denials. Use reported_event only for news. Never vote on the fixed lead.
    """

    [
      %{system | content: system.content <> "\n" <> instruction},
      %{user | content: Jason.encode!(Map.put(packet, "candidates", items), escape: :html_safe)}
    ]
  end

  def expand(output, frozen) when is_map(output) do
    slots = entries(frozen)

    if map_size(output) == length(slots) do
      Enum.reduce_while(slots, [], fn {key, item}, acc ->
        case Map.fetch(output, key) do
          {:ok, nil} ->
            {:cont, acc}

          {:ok, %{"sense" => sense, "relation" => rel, "why" => why} = pick}
          when map_size(pick) == 3 and is_binary(why) ->
            meaning = senses(item)[sense]

            if is_binary(meaning) and rel in relations(item) and
                 length(String.to_charlist(why)) in 4..@limit and length(acc) < 6 do
              row = %{
                "meaning_id" => meaning,
                "candidate_id" => item["candidate_id"],
                "relation" => rel,
                "reason" => why,
                "evidence_ids" => Enum.map(item["spans"], & &1["evidence_id"])
              }

              {:cont, [row | acc]}
            else
              {:halt, :invalid}
            end

          _ ->
            {:halt, :invalid}
        end
      end)
      |> finish()
    else
      {:error, :invalid_selection}
    end
  end

  def expand(_, _), do: {:error, :invalid_selection}
  defp finish(:invalid), do: {:error, :invalid_selection}

  defp finish(rows),
    do:
      {:ok,
       %{
         "decision" => if(rows == [], do: "abstain", else: "select"),
         "selected" => Enum.reverse(rows)
       }}
end
