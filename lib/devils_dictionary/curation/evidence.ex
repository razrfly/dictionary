defmodule DevilsDictionary.Curation.Evidence do
  @moduledoc """
  Exact, bounded evidence projected from existing revisions (#318 §11).
  No store, network, model calls or claim creation. Offsets count Unicode
  graphemes, as Elixir String functions do; source text is never normalized.
  Missing rights, identity or revision information fails closed.
  """
  alias DevilsDictionary.Curation.Digest

  @version "evidence-envelope-v1"

  def version, do: @version

  @doc "Exact projection for new fixtures; never silently clips a passage or drops a path. Historical project/3 stays unchanged."
  def project_exact(attrs, payload, paths) do
    cond do
      not is_list(paths) or length(paths) not in 1..2 ->
        {:error, :invalid_exact_paths}

      not Enum.all?(paths, fn path ->
        text = at(payload, path)
        is_binary(text) and String.length(text) in 1..600
      end) ->
        {:error, :missing_or_oversized_exact_passage}

      true ->
        {:ok, project(attrs, payload, paths)}
    end
  end

  def project(attrs, payload, paths) do
    spans =
      paths
      |> Enum.take(2)
      |> Enum.flat_map(fn path ->
        case at(payload, path) do
          text when is_binary(text) and text != "" ->
            text = String.slice(text, 0, 600)
            locator = %{"path" => path, "start" => 0, "length" => String.length(text)}
            identity = %{"revision" => attrs["revision"], "locator" => locator}

            [
              %{
                "evidence_id" => Digest.term(identity),
                "field" => List.last(path),
                "locator" => locator,
                "text" => text,
                "sha256" => Digest.sha256(text)
              }
            ]

          _ ->
            []
        end
      end)

    attrs
    |> Map.put("envelope_version", @version)
    |> Map.put("spans", spans)
    |> Map.put("evidence_sha256", Digest.term(spans))
  end

  def verify(envelope, payload) do
    spans = envelope["spans"] || []

    valid =
      is_list(spans) and length(spans) in 1..2 and
        Enum.all?(spans, fn span ->
          with true <- is_map(span),
               %{"path" => path, "start" => start, "length" => length} <- span["locator"],
               true <-
                 is_integer(start) and start >= 0 and is_integer(length) and length in 1..600,
               text when is_binary(text) <- at(payload, path) do
            expected = String.slice(text, start, length)

            span["text"] == expected and String.length(expected) == length and
              span["sha256"] == Digest.sha256(expected) and
              span["evidence_id"] ==
                Digest.term(%{"revision" => envelope["revision"], "locator" => span["locator"]})
          else
            _ -> false
          end
        end)

    if valid and envelope["evidence_sha256"] == Digest.term(spans),
      do: :ok,
      else: {:error, :span_mismatch}
  end

  def status(e, meanings, now, use \\ :model) do
    rights = if is_map(e["permitted_use"]), do: e["permitted_use"], else: %{}

    cond do
      e["status"] != "ok" -> e["status"] || "unavailable"
      e["envelope_version"] != @version -> "malformed"
      not safe_url?(e["source_url"]) -> "source_url_missing"
      not is_map(e["revision"]) or e["revision"] == %{} -> "revision_missing"
      not is_binary(e["candidate_id"]) -> "candidate_missing"
      not is_list(e["meaning_ids"]) or e["meaning_ids"] == [] -> "meaning_unavailable"
      not Enum.all?(e["meaning_ids"], &(&1 in meanings)) -> "wrong_sense"
      is_nil(e["attribution"]) or e["attribution"] == "" -> "attribution_missing"
      not valid_time?(e["observed_at"]) -> "observation_missing"
      future?(e["observed_at"], now) -> "observation_in_future"
      e["expires_at"] && not valid_time?(e["expires_at"]) -> "malformed_expiry"
      expired?(e["expires_at"], now) -> "expired"
      rights["display"] != true -> "display_restricted"
      use == :model and rights["model_input"] != true -> "model_restricted"
      (e["spans"] || []) == [] -> "no_substantive_evidence"
      not valid_spans?(e) -> "malformed_evidence"
      true -> "ok"
    end
  end

  defp valid_spans?(e) do
    spans = e["spans"]

    is_list(spans) and length(spans) in 1..2 and
      Enum.all?(spans, fn span ->
        is_map(span) and is_binary(span["text"]) and String.length(span["text"]) in 1..600 and
          valid_locator?(span) and
          span["sha256"] == Digest.sha256(span["text"]) and
          span["evidence_id"] ==
            Digest.term(%{"revision" => e["revision"], "locator" => span["locator"]})
      end) and e["evidence_sha256"] == Digest.term(spans)
  end

  defp valid_locator?(%{
         "locator" => %{"path" => path, "start" => start, "length" => size},
         "text" => text,
         "field" => field
       }) do
    is_list(path) and path != [] and
      Enum.all?(path, &(is_binary(&1) or (is_integer(&1) and &1 >= 0))) and
      is_integer(start) and start >= 0 and is_integer(size) and size in 1..600 and
      size == String.length(text) and field == List.last(path)
  end

  defp valid_locator?(_), do: false

  def receipt(e) do
    e
    |> Map.drop(["spans", "label"])
    |> Map.put("spans", Enum.map(e["spans"] || [], &Map.drop(&1, ["text"])))
  end

  def at(value, []), do: value
  def at(value, [key | rest]) when is_map(value), do: at(Map.get(value, key), rest)

  def at(value, [key | rest]) when is_list(value) and is_integer(key),
    do: at(Enum.at(value, key), rest)

  def at(_, _), do: nil

  def safe_url?(value) when is_binary(value) do
    case URI.parse(value) do
      %URI{scheme: scheme, host: host, userinfo: nil} when scheme in ["https", "http"] ->
        is_binary(host) and host != ""

      _ ->
        false
    end
  end

  def safe_url?(_), do: false

  defp valid_time?(value) when is_binary(value),
    do: match?({:ok, _, _}, DateTime.from_iso8601(value))

  defp valid_time?(_), do: false
  defp expired?(nil, _), do: false

  defp expired?(value, now) do
    case DateTime.from_iso8601(value) do
      {:ok, at, _} -> DateTime.compare(at, now) != :gt
      _ -> true
    end
  end

  defp future?(value, now) do
    {:ok, at, _} = DateTime.from_iso8601(value)
    DateTime.compare(at, now) == :gt
  end
end
