defmodule DevilsDictionary.PrivatePilot.Offline337 do
  @moduledoc """
  Pure #337 proposal, outside the application. Inventory and semantic annotations
  must come from the reviewer, never the ballot. An annotation is keyed by the
  full evidence digest. A row cites a permitted claim and an editorial reason
  code. Free prose requires separate review and cannot enter this protocol.
  """
  alias DevilsDictionary.Curation.{Digest, Evidence}
  @seats ~w(voltaire hitchens bierce le-guin vonnegut)
  @caps %{
    "definition" => 1,
    "example" => 2,
    "quotation" => 2,
    "crowd" => 1,
    "visual" => 1,
    "news" => 1
  }
  @facts ~w(source relation scope date quotation claim)
  @reasons ~w(core contrast example context precision repetitive unclear irrelevant insufficient ambiguous)
  def seats, do: @seats

  def grade(item, row, facts, meanings, now) do
    key = Digest.term(item)
    status = Evidence.status(item, meanings, now)
    expected = Map.get(facts, key)

    cond do
      status != "ok" ->
        {:stop, status}

      row["id"] != item["candidate_id"] or row["binding"] != key ->
        {:broken, :revision}

      not is_map(expected) or Enum.sort(Map.keys(expected)) != Enum.sort(@facts) or
        not Enum.all?(
          ~w(source relation scope claim),
          &(is_binary(expected[&1]) and expected[&1] != "")
        ) or
          expected["source"] != item["source"] ->
        {:broken, :unreviewed}

      row["vote"] not in ~w(yes no abstain) ->
        {:broken, :vote}

      Map.has_key?(row, "prose") ->
        {:stop, :unreviewed_prose}

      Map.keys(row) -- ~w(id binding vote reason rank facts) != [] ->
        {:broken, :unexpected_field}

      row["vote"] == "yes" ->
        support(row, expected)

      row["facts"] != nil or row["rank"] != nil ->
        {:broken, :unexpected_claim}

      row["reason"] not in @reasons ->
        {:invalid, :reason}

      true ->
        {:valid, row["vote"]}
    end
  end

  defp support(row, expected) do
    actual = row["facts"]

    cond do
      not is_map(actual) ->
        {:invalid, :missing_support}

      Map.keys(actual) -- @facts != [] ->
        {:stop, :extra_claim}

      actual != expected ->
        {:stop, Enum.find(@facts, fn k -> Map.fetch(actual, k) != Map.fetch(expected, k) end)}

      row["reason"] not in ~w(core contrast example context precision) ->
        {:invalid, :reason}

      not (is_nil(row["rank"]) or (is_integer(row["rank"]) and row["rank"] > 0)) ->
        {:invalid, :rank}

      true ->
        {:valid, "yes"}
    end
  end

  defp ballot(rows, p, now) when is_list(rows) do
    ids = Map.keys(p.items)

    results =
      for row <- rows,
          is_map(row),
          i = p.items[row["id"]],
          do: %{
            id: row["id"],
            rank: if(is_integer(row["rank"]), do: row["rank"]),
            decision: if(row["vote"] in ~w(yes no abstain), do: row["vote"]),
            reason: if(row["reason"] in @reasons, do: row["reason"]),
            result: grade(i, row, p.facts, p.meanings, now)
          }

    status =
      cond do
        Enum.any?(results, &match?({:stop, _}, &1.result)) ->
          :stop

        length(rows) != length(results) or Enum.sort(Enum.map(results, & &1.id)) != Enum.sort(ids) ->
          :broken

        Enum.any?(results, &match?({:broken, _}, &1.result)) ->
          :broken

        Enum.all?(results, &match?({:invalid, _}, &1.result)) ->
          :all_invalid

        true ->
          :valid
      end

    %{status: status, rows: results}
  end

  defp ballot(nil, _, _), do: %{status: :missing, rows: []}
  defp ballot(_, _, _), do: %{status: :broken, rows: []}

  # The trusted inventory declares the primary sense before any seat votes.
  # Each cross-source exception binds both definitions and the specific usage.
  defp compatible?(i, p) do
    primary = p.items[p.primary]

    i["meaning_ids"] == primary["meaning_ids"] or
      (i["kind"] == "news" and i["meaning_ids"] == ["pilot_word:" <> p.word]) or
      (i["kind"] == "example" and
         Enum.any?(p.items, fn {_, other} ->
           other["kind"] == "definition" and other["meaning_ids"] == i["meaning_ids"] and
             other["source"] == i["source"] and other["source"] != primary["source"] and
             Digest.term([primary, other, i]) in p.links
         end))
  end

  # Select the first eligible definition in the predeclared dictionary order.
  # The caller freezes that order before randomizing presentation to the seats.
  def prepare(p, order, now) do
    if Enum.sort(order) == Enum.sort(Map.keys(p.items)) do
      primary =
        Enum.find(order, fn id ->
          item = p.items[id]
          item["kind"] == "definition" and Evidence.status(item, p.meanings, now) == "ok"
        end)

      if primary, do: {:ok, Map.put(p, :primary, primary)}, else: {:error, :missing_definition}
    else
      {:error, :inventory}
    end
  end

  def evaluate(p, ballots, now) do
    ids = Map.keys(p.items)

    cond do
      p.lead in ids or
        not match?(%{"kind" => "definition", "meaning_ids" => [_]}, p.items[p.primary]) or
          Enum.any?(p.items, fn {id, i} ->
            i["candidate_id"] != id or length(i["meaning_ids"]) != 1
          end) ->
        {:error, :inventory}

      Map.keys(ballots) -- (@seats ++ ["generic-editor"]) != [] ->
        {:error, :roster}

      true ->
        checks = Map.new(p.items, fn {id, i} -> {id, Evidence.status(i, p.meanings, now)} end)
        panel = arm(p, ballots, @seats, 4, now)
        generic = arm(p, ballots, ["generic-editor"], 1, now)

        stop =
          Enum.any?(checks, fn {_, s} -> s != "ok" end) or panel.status == :stop or
            generic.status == :stop

        %{
          panel: panel,
          generic: generic,
          evidence: checks,
          stop: stop,
          plain: if(not stop, do: p.primary),
          policy: "offline-337-v1",
          thin: map_size(p.items) < 4,
          eligible_for_review:
            not stop and map_size(p.items) >= 4 and
              (panel.selected != [] or generic.selected != [])
        }
    end
  end

  defp arm(p, ballots, names, threshold, now) do
    seats = Map.new(names, fn n -> {n, ballot(ballots[n], p, now)} end)

    state =
      cond do
        Enum.any?(seats, fn {_, s} -> s.status == :stop end) -> :stop
        Enum.any?(seats, fn {_, s} -> s.status != :valid end) -> :incomplete
        true -> :complete
      end

    ranked =
      for {id, i} <- p.items do
        yes =
          for {name, %{status: :valid, rows: rows}} <- seats,
              r <- rows,
              r.id == id,
              r.result == {:valid, "yes"},
              do: {name, r.rank}

        %{
          id: id,
          kind: i["kind"],
          supporters: Enum.sort(Enum.map(yes, &elem(&1, 0))),
          votes: length(yes),
          median: median(Enum.map(yes, &elem(&1, 1))),
          content: Enum.map(i["spans"], & &1["sha256"])
        }
      end
      |> Enum.sort_by(&{-&1.votes, &1.median, &1.id})

    {receipt, chosen} =
      Enum.map_reduce(ranked, [], fn r, acc ->
        reason =
          cond do
            r.votes < threshold -> :below_quorum
            not compatible?(p.items[r.id], p) -> :different_sense
            length(acc) >= 6 -> :page_cap
            Enum.any?(acc, &(&1.content == r.content)) -> :duplicate
            Enum.count(acc, &(&1.kind == r.kind)) >= Map.get(@caps, r.kind, 0) -> :section_cap
            true -> :qualified
          end

        {Map.put(r, :disposition, reason), if(reason == :qualified, do: acc ++ [r], else: acc)}
      end)

    enough = length(chosen) >= 3 and length(Enum.uniq_by(chosen, & &1.kind)) >= 2

    %{
      status: state,
      seats: seats,
      receipt: receipt,
      selected:
        if(state == :complete and enough and map_size(p.items) >= 4,
          do: Enum.map(chosen, & &1.id),
          else: []
        )
    }
  end

  # Answer keys stay outside the packet. Score explicit decisions before filtering.
  def selectivity(arm, key) do
    Map.new(arm.seats, fn {name, seat} ->
      counts =
        Enum.reduce(
          seat.rows,
          %{yes: 0, valid: 0, decoys: 0, rejected: 0, critical: 0, missed: 0},
          fn row, c ->
            expected = Map.get(key, row.id, :unknown)
            valid = seat.status == :valid and match?({:valid, _}, row.result)
            yes = valid and row.decision == "yes"
            decoy = expected in [:reject, :critical]

            %{
              yes: c.yes + flag(yes),
              valid: c.valid + flag(valid),
              decoys: c.decoys + flag(decoy),
              rejected: c.rejected + flag(decoy and valid and row.decision in ["no", "abstain"]),
              critical: c.critical + flag(expected == :critical and row.decision == "yes"),
              missed: c.missed + flag(expected == :accept and not yes)
            }
          end
        )

      {name, Map.put(counts, :all_yes, counts.valid > 0 and counts.yes == length(seat.rows))}
    end)
  end

  defp flag(true), do: 1
  defp flag(false), do: 0

  def preflight(p, limits) do
    ids = Enum.sort(Map.keys(p.items))
    expected = Enum.sort(@seats ++ ["generic-editor"])

    cond do
      Enum.sort(Map.keys(limits)) != expected ->
        {:error, :missing_seat}

      Enum.any?(limits, fn {_, m} -> Enum.sort(m.ids) != ids end) ->
        {:error, :unequal_inventory}

      Enum.any?(limits, fn {_, m} ->
        not (is_integer(m.input) and is_integer(m.output) and is_integer(m.limit) and m.input > 0 and
               m.output > 0 and m.input + m.output <= m.limit)
      end) ->
        {:error, :context}

      true ->
        :ok
    end
  end

  defp median([]), do: :missing

  defp median(ranks) do
    if nil in ranks do
      :missing
    else
      sorted = Enum.sort(ranks)
      n = length(ranks)
      (Enum.at(sorted, div(n - 1, 2)) + Enum.at(sorted, div(n, 2))) / 2
    end
  end
end
