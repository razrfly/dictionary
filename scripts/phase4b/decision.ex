defmodule DevilsDictionary.PrivatePilot.Decision do
  @moduledoc """
  Private pilot-v1 adjudication only. The caller supplies one current, trusted
  inventory and a frozen packet. No dispatch, persistent writes or publication.
  Counts support for the same candidate and sense. An abstention occupies a seat.
  """
  alias DevilsDictionary.Curation.{EvidenceSelection, FactCoverage}
  alias DevilsDictionary.Curation.Runtime.EvidencePacket
  alias DevilsDictionary.PrivatePilot

  @caps %{
    "definition" => 1,
    "example" => 2,
    "quotation" => 2,
    "news" => 1,
    "visual" => 1,
    "crowd" => 1
  }

  def decide(ballots, frozen, inventory, now) do
    names = PrivatePilot.names()

    with :ok <- EvidencePacket.verify(frozen, inventory, now),
         true <- is_map(ballots) and Enum.sort(Map.keys(ballots)) == Enum.sort(names),
         {:ok, valid} <- collect(names, ballots, frozen, inventory, now) do
      {:ok, rank(valid, frozen.packet["candidates"], inventory.target["word"], now, 4)}
    else
      false -> {:error, :incomplete_panel}
      error -> error
    end
  end

  defp collect(names, ballots, frozen, inv, now) do
    Enum.reduce_while(names, {:ok, %{}}, fn name, {:ok, acc} ->
      case validate(ballots[name], frozen, inv, now) do
        {:ok, rows} -> {:cont, {:ok, Map.put(acc, name, rows)}}
        _ -> {:halt, {:error, {:invalid_ballot, name}}}
      end
    end)
  end

  def validate(output, frozen, inv, now) do
    with {:ok, rows} <- EvidenceSelection.validate_contract(output, frozen, inv, now, "pilot-v1") do
      {:ok, Enum.map(rows, &Map.put(&1, "flags", FactCoverage.citation_checks([&1], frozen)))}
    end
  end

  # A capitalized name alone cannot establish ordinary usage. This is a
  # conservative shortlist test, not a general semantic classifier.
  def ordinary_usage?(text, word) do
    pattern =
      Regex.compile!("(?<![\\p{L}\\p{N}])" <> Regex.escape(word) <> "(?![\\p{L}\\p{N}])", "u")

    Regex.match?(pattern, text)
  end

  defp kind(%{"candidate_id" => "crowd:" <> _}), do: "crowd"
  defp kind(item), do: item["kind"]

  def edition(ballots, frozen, now, threshold) do
    expected =
      case threshold do
        4 -> PrivatePilot.names()
        1 -> ["generic-editor"]
      end

    ^expected = Enum.map(ballots, & &1.persona)

    valid =
      Map.new(ballots, fn b ->
        rows =
          for v <- b.votes,
              v.decision == :yes,
              do: %{
                "candidate_id" => v.id,
                "meaning_id" => v.meaning,
                "rank" => Map.get(v, :rank)
              }

        {b.persona, rows}
      end)

    rank(
      valid,
      frozen.packet["candidates"],
      frozen.packet["target"]["word"],
      now,
      threshold,
      frozen.packet["target"]["edition_policy"]
    )
    |> Map.delete(:ballots)
  end

  # Only this reviewed example illustrates the shared core of the two senses.
  # Changed spans, different sources and quotations require separate review.
  @reviewed [
    {"sense-107725", "wordnet", "sense_revision:107725",
     "0bdbf3d56e149190c801ded9823a2f1b7cda38b43596eae32a832e353114fa38"},
    {"sense-250258", "wiktionary", "sense_revision:250258",
     "5dc6eaae251510203117964d62076b8825bef2fae156d4fcf99c246588eeb435"},
    {"example-250258-0", "wiktionary", "sense_revision:250258",
     "468cc9278728539f17fc20732bb1a50c238a03d683df0d8c7c896e65d5d06cf9"}
  ]
  def reviewed_match?(
        "pilot-v8",
        "nepotism",
        %{id: "sense-107725", meaning: "sense_revision:107725"},
        %{id: "example-250258-0", kind: "example", meaning: "sense_revision:250258"},
        items
      ) do
    Enum.all?(@reviewed, fn {id, source, meaning, hash} ->
      match?(
        %{"source" => ^source, "meaning_ids" => [^meaning], "spans" => [%{"sha256" => ^hash}]},
        items[id]
      )
    end)
  end

  def reviewed_match?(_, _, _, _, _), do: false

  defp rank(valid, items, word, now, threshold, version \\ nil) do
    support =
      for {name, rows} <- valid, row <- rows, reduce: %{} do
        acc -> Map.update(acc, {row["candidate_id"], row["meaning_id"]}, [name], &[name | &1])
      end

    totals =
      for {_, rows} <- valid, row <- rows, reduce: %{} do
        acc ->
          Map.update(
            acc,
            {row["candidate_id"], row["meaning_id"]},
            row["rank"] || 0,
            &(&1 + (row["rank"] || 0))
          )
      end

    ranked =
      for {item, i} <- Enum.with_index(items),
          meaning <- item["meaning_ids"],
          id = item["candidate_id"],
          voters = Map.get(support, {id, meaning}, []),
          voters != [] do
        %{
          id: id,
          meaning: meaning,
          kind: kind(item),
          voters: Enum.sort(voters),
          order: i,
          content: Enum.map(item["spans"], & &1["sha256"])
        }
      end
      |> Enum.sort_by(&{-length(&1.voters), totals[{&1.id, &1.meaning}], &1.order, &1.meaning})

    by_id = Map.new(items, &{&1["candidate_id"], &1})
    primary = Enum.find(ranked, &(&1.kind == "definition" and length(&1.voters) >= threshold))

    {chosen, receipt} =
      Enum.reduce(ranked, {[], []}, fn item, {picks, log} ->
        status =
          cond do
            length(item.voters) < threshold ->
              :proposed

            item.kind == "news" and not PrivatePilot.Runner.current_news?(by_id[item.id], now) ->
              :ineligible_news

            item.kind == "news" and
                not Enum.any?(by_id[item.id]["spans"], &ordinary_usage?(&1["text"], word)) ->
              :unverified_usage

            item.kind in ~w(example quotation) and primary != nil and
              item.meaning != primary.meaning and
                not reviewed_match?(version, word, primary, item, by_id) ->
              :different_sense

            length(picks) >= 6 ->
              :page_cap

            Enum.any?(picks, &(&1.id == item.id or &1.content == item.content)) ->
              :duplicate

            Enum.count(picks, &(&1.kind == item.kind)) >= Map.get(@caps, item.kind, 0) ->
              :section_cap

            true ->
              :chosen
          end

        {if(status == :chosen, do: picks ++ [item], else: picks),
         [
           Map.put(
             if(status == :chosen and reviewed_match?(version, word, primary, item, by_id),
               do: Map.put(item, :matched_to, primary.id),
               else: item
             ),
             :status,
             status
           )
           | log
         ]}
      end)

    enough = length(chosen) >= 3 and length(Enum.uniq_by(chosen, & &1.kind)) >= 2

    %{
      status: if(enough, do: :consensus, else: :no_consensus),
      selected: if(enough, do: Enum.map(chosen, & &1.id), else: []),
      receipt: Enum.reverse(receipt),
      ballots: valid
    }
  end
end
