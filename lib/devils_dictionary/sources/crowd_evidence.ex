defmodule DevilsDictionary.Sources.CrowdEvidence do
  @moduledoc """
  Explicit, bounded individual Urban Dictionary retrieval (#320 owner decision).
  Uses existing revisioned source records; never browser forwarding, a bulk
  scrape, dictionary sense creation or inference. Admission is shared with the bounded visit worker.
  """
  alias DevilsDictionary.{Sources, Repo}
  alias DevilsDictionary.Curation.Evidence

  def fetch(term, ids, opts \\ []) do
    with :ok <- validate_target(term, ids),
         do: DevilsDictionary.Sources.EvidenceLifecycle.fetch_crowd(term, ids, opts)
  end

  def retrieve(term, lexeme_ids, opts \\ []) when is_binary(term) and is_list(lexeme_ids) do
    now = Keyword.get(opts, :now, DateTime.utc_now())
    source = Sources.get_source_by_slug("urban-dictionary")

    with true <- DevilsDictionary.Sources.UrbanDictionary.enabled?(),
         %{active: true} <- source,
         :ok <- validate_target(term, lexeme_ids),
         {:ok, wait_ms} <- Keyword.fetch!(opts, :claim).("urban-dictionary:definition"),
         :ok <- wait(wait_ms),
         {:ok, response} <-
           Req.get(
             "https://api.urbandictionary.com/v0/define",
             Keyword.merge(
               Keyword.get(opts, :req_options, []),
               params: [term: term],
               retry: false,
               redirect: false,
               receive_timeout: 15_000,
               into: DevilsDictionary.Sources.BoundedBody.collector(1_048_576)
             )
           ),
         {:ok, entry} <- choose(response, term) do
      # Keep only one exact span, attribution and identifiers; no full API response.
      text = String.slice(entry["definition"], 0, 600)

      raw = %{
        "evidence_term" => term,
        "definition_id" => entry["defid"],
        "evidence" => text,
        "definition_sha256" => DevilsDictionary.Curation.Digest.sha256(entry["definition"]),
        "definition_characters" => String.length(entry["definition"]),
        "meaning_ids" => Enum.map(lexeme_ids, &"lexeme:#{&1}"),
        "published_at" => entry["written_on"],
        "observed_at" => DateTime.to_iso8601(now),
        "expires_at" => DateTime.to_iso8601(DateTime.add(now, 86_400)),
        "attribution" => entry["author"] <> " · Urban Dictionary",
        "permitted_use" => %{
          "display" => true,
          "model_input" => true,
          "classification" => "owner_directed_individual_attributed_definition",
          "retention" => "bounded_span; eligibility_expiry_and_physical_redaction",
          "validity_seconds" => 86_400,
          "license" => "Contributor content; no open license asserted"
        }
      }

      {:ok,
       {:record, source,
        %{
          external_id: "evidence:#{term}:#{entry["defid"]}",
          url: entry["permalink"],
          raw: raw
        }}}
    else
      false -> {:error, :disabled}
      nil -> {:error, :not_installed}
      %{active: false} -> {:error, :disabled}
      {:error, _} = error -> error
    end
  end

  defp wait(n) do
    if n > 0, do: Process.sleep(n)
    :ok
  end

  defp validate_target(term, ids) do
    import Ecto.Query
    alias DevilsDictionary.Registry.Lexeme

    matched =
      Repo.all(
        from l in Lexeme,
          where: l.object_id in ^ids and l.lemma == ^term,
          select: l.object_id
      )
      |> Enum.sort()

    if term != "" and String.length(term) <= 100 and ids != [] and length(ids) <= 12 and
         matched == Enum.sort(Enum.uniq(ids)), do: :ok, else: {:error, :meaning_mismatch}
  end

  defp choose(%{private: %{body_capped: true}}, _), do: {:error, :response_too_large}

  defp choose(%{status: 200, body: body} = response, term) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> choose(%{response | body: decoded}, term)
      _ -> {:error, :malformed_response}
    end
  end

  defp choose(%{status: 200, body: %{"list" => entries}}, term) when is_list(entries) do
    # Provider order is preserved; no popularity/quality inference is made.
    found =
      Enum.find(entries, fn e ->
        is_map(e) and is_binary(e["word"]) and
          String.downcase(String.trim(e["word"])) == String.downcase(term) and
          is_integer(e["defid"]) and is_binary(e["definition"]) and
          String.trim(e["definition"]) != "" and
          is_binary(e["author"]) and e["author"] != "" and valid_permalink?(e["permalink"])
      end)

    if found, do: {:ok, found}, else: {:error, :no_exact_definition}
  end

  defp choose(%Req.Response{status: 429} = response, _) do
    seconds =
      case Req.Response.get_header(response, "retry-after") do
        [value | _] ->
          case Integer.parse(value) do
            {n, ""} when n > 0 and n <= 31_536_000 -> n
            _ -> 86_400
          end

        _ ->
          60
      end

    {:error, {:rate_limited, seconds}}
  end

  defp choose(%{status: status}, _) when status != 200, do: {:error, {:http_status, status}}
  defp choose(_, _), do: {:error, :malformed_response}

  defp valid_permalink?(url) do
    Evidence.safe_url?(url) and
      URI.parse(url).host in ["www.urbandictionary.com", "urbandictionary.com"]
  end
end
