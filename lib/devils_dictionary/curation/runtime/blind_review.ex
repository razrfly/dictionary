defmodule DevilsDictionary.Curation.Runtime.BlindReview do
  @moduledoc """
  Versioned offline review lifecycle. Reviewer exports never contain arm metadata.
  Reveal requires a complete, hash-bound initial rating seal. This is a workflow
  guard, not an OS security boundary: an executor with raw-file access is exposed
  and cannot claim independent blinding. Never generates or repairs model output.
  """
  alias DevilsDictionary.Curation.Digest
  @version "blind-review-v2"
  @context ~w(word intended_meaning persona principles source_refs fixed_lead evidence)

  def prepare(root, cases, nonce) when is_binary(nonce) and byte_size(nonce) >= 32 do
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    escrow = Path.join(root, "escrow")
    File.mkdir!(escrow)
    File.chmod!(escrow, 0o700)

    {cards, mapping} =
      Enum.map_reduce(cases, [], fn c, acc ->
        [a, b] = c["outputs"]
        <<bit, _::binary>> = :crypto.mac(:hmac, :sha256, nonce, c["case_id"])
        ordered = if rem(bit, 2) == 0, do: [a, b], else: [b, a]

        {outputs, rows} =
          Enum.zip(~w(L R), ordered)
          |> Enum.map_reduce([], fn {label, o}, rows ->
            output = o["output"]
            selected = if is_map(output), do: Map.get(output, "selected", []), else: []
            reasons = if is_list(selected), do: selected, else: []

            ids =
              reasons
              |> Enum.with_index(1)
              |> Enum.filter(fn {r, _} -> is_map(r) and is_binary(r["reason"]) end)
              |> Enum.map(fn {_, i} -> c["case_id"] <> label <> to_string(i) end)

            public = %{
              "blind" => label,
              "status" => public_status(o["status"]),
              "unchanged_output" => output,
              "reason_ids" => ids
            }

            {public, rows ++ [%{"case_id" => c["case_id"], "blind" => label, "arm" => o["arm"]}]}
          end)

        card =
          Map.take(c, @context) |> Map.put("case_id", c["case_id"]) |> Map.put("outputs", outputs)

        {card, acc ++ rows}
      end)

    true = length(Enum.uniq_by(cards, & &1["case_id"])) == length(cards)
    review = %{"version" => @version, "cases" => cards, "human_ratings" => nil}
    write_new(root, "review.json", review)
    write_new(escrow, "mapping.json", mapping)

    write_new(root, "commitment.json", %{
      "review_hash" => Digest.term(review),
      "mapping_hash" => Digest.term(mapping),
      "nonce_hash" => Digest.sha256(nonce)
    })

    # No mapping, arm-named status, timings, stage count, config or raw path returned.
    {:ok, %{review_path: Path.join(root, "review.json"), commitment: Digest.term(review)}}
  end

  def expose(root, reason) when is_binary(reason) and reason != "",
    do:
      write_new(root, "exposure.json", %{
        "reason" => reason,
        "at" => DateTime.to_iso8601(DateTime.utc_now())
      })

  def seal(root, ratings) do
    review = read(root, "review.json")

    exposed =
      File.exists?(Path.join(root, "exposure.json")) or
        ratings["review_access"] == "raw_or_status_exposed"

    with :ok <- validate_ratings(review, ratings),
         true <-
           not exposed or ratings["assessment_kind"] in ~w(ai_assisted_exposed human_exposed) do
      write_new(root, "initial-ratings.json", ratings)

      seal = %{
        "version" => @version,
        "review_hash" => Digest.term(review),
        "ratings_hash" => Digest.term(ratings),
        "exposed" => exposed,
        "blinding_attested" => not exposed,
        "qualification_ready" => false
      }

      write_new(root, "seal.json", seal)
      {:ok, seal}
    else
      _ -> {:error, :incomplete_or_mislabelled_review}
    end
  end

  def reveal(root) do
    with true <- File.exists?(Path.join(root, "seal.json")),
         seal = read(root, "seal.json"),
         true <- seal["review_hash"] == Digest.term(read(root, "review.json")),
         true <- seal["ratings_hash"] == Digest.term(read(root, "initial-ratings.json")),
         true <- not File.exists?(Path.join(root, "exposure.json")) or seal["exposed"],
         commitment = read(root, "commitment.json"),
         mapping = read(Path.join(root, "escrow"), "mapping.json"),
         true <- commitment["mapping_hash"] == Digest.term(mapping) do
      {:ok,
       %{
         mapping: mapping,
         blinding_attested: seal["blinding_attested"],
         assessment_kind: read(root, "initial-ratings.json")["assessment_kind"]
       }}
    else
      _ -> {:error, :ratings_not_sealed_or_changed}
    end
  end

  def validate_ratings(review, ratings) do
    expected =
      for c <- review["cases"],
          o <- c["outputs"],
          do: {c["case_id"], o["blind"], o["reason_ids"], o["status"]}

    rows = ratings["outputs"]
    kind = ratings["assessment_kind"]

    valid =
      ratings["review_access"] in ~w(packet_only raw_or_status_exposed) and
        ratings["review_access"] == "raw_or_status_exposed" ==
          kind in ~w(ai_assisted_exposed human_exposed) and
        kind in ~w(ai_assisted ai_assisted_exposed independent_human human_exposed) and
        is_binary(ratings["rater"]) and ratings["rater"] != "" and
        is_binary(ratings["rated_at"]) and
        match?({:ok, _, _}, DateTime.from_iso8601(ratings["rated_at"])) and
        is_list(ratings["assistance"]) and
        (kind not in ~w(independent_human human_exposed) or ratings["assistance"] == []) and
        is_list(rows) and Enum.all?(rows, &is_map/1) and length(rows) == length(expected) and
        length(Enum.uniq_by(rows, &{&1["case_id"], &1["blind"]})) == length(rows)

    if valid and
         Enum.all?(expected, fn {id, blind, ids, status} ->
           r = Enum.find(rows, &(&1["case_id"] == id and &1["blind"] == blind))
           rs = r && r["reasons"]

           is_map(r) and is_list(rs) and Enum.all?(rs, &is_map/1) and
             Enum.sort(Enum.map(rs, & &1["reason_id"])) == Enum.sort(ids) and
             Enum.all?(rs, &(&1["support"] in ~w(supported unsupported insufficient unsure))) and
             r["usefulness"] in [0, 1, 2, 3, "unsure"] and r["fidelity"] in [0, 1, 2, "unsure"] and
             r["abstention"] in [nil, "correct", "incorrect", "unsure"] and
             (status != "abstained" or r["abstention"] in ~w(correct incorrect unsure)) and
             (status not in ~w(refused_or_incomplete not_run) or r["usefulness"] == 0) and
             Enum.all?(
               ~w(attribution genre uncertainty),
               &(r[&1] in ~w(preserved lost not_applicable unsure))
             )
         end), do: :ok, else: {:error, :invalid_or_incomplete_ratings}
  end

  defp public_status(s) when s in ~w(accepted abstained not_run), do: s
  defp public_status(_), do: "refused_or_incomplete"
  defp read(root, name), do: Path.join(root, name) |> File.read!() |> Jason.decode!()

  defp write_new(root, name, data) do
    path = Path.join(root, name)
    File.write!(path, Jason.encode!(data, pretty: true), [:exclusive])
    File.chmod!(path, 0o600)
    :ok
  end
end
