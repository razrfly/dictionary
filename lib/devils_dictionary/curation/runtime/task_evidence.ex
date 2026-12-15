defmodule DevilsDictionary.Curation.Runtime.TaskEvidence do
  @moduledoc "Exact hash-pinned private development sources; no discovery, inference or expected answers."
  alias DevilsDictionary.Curation.{Digest, Evidence}
  @sha "660f9a897a797dca80b961357957935e68368f9b494e3728a0651dba5072d638"
  @path "/Volumes/LLM Models/dictionary/private/phase4-task-comparison-v1/dataset.json"
  def version, do: "task-structure-development-v1"
  def hash, do: @sha

  def cases,
    do: [
      %{"word" => "flattery", "persona" => "voltaire"},
      %{"word" => "distance", "persona" => "hitchens"},
      %{"word" => "gratitude", "persona" => "hitchens"}
    ]

  def inventory(word) when word in ~w(flattery distance gratitude) do
    bytes = File.read!(@path)
    if Digest.sha256(bytes) != @sha, do: raise("development fixture hash changed")
    data = Jason.decode!(bytes)
    lex = Enum.find(data["lexical"], &(&1["word"] == word))
    source = Enum.find(data["sources"], &(&1["word"] == word))
    id = lex["meaning_id"]
    # The lead is context, never an eligible/votable highlight.
    lead = %{
      "text" => hd(lex["record"]["definition"]),
      "meaning_id" => id,
      "source_url" => lex["url"],
      "attribution" => lex["attribution"],
      "role" => "fixed read-only lead, not eligible for selection"
    }

    target = %{"word" => word, "fixed_lead" => lead}
    doc = %{"passages" => source["passages"]}

    attrs = %{
      "candidate_id" => source["candidate_id"],
      "source" => "task-development-primary-source",
      "kind" => if(word == "distance", do: "news", else: "quotation"),
      "source_genre" => source["genre"],
      "meaning_ids" => [id],
      "revision" => %{"dataset" => version(), "source_sha256" => Digest.term(source)},
      "source_url" => source["source_url"],
      "attribution" => source["attribution"],
      "observed_at" => data["observed_at"],
      "published_at" => if(word == "distance", do: "1991-01-16T00:00:00Z", else: nil),
      "expires_at" => nil,
      "status" => "ok",
      "projection" =>
        "Exact primary-source passages; whitespace-normalized; source genre, publication/update distinction and uncertainty retained; no images",
      "permitted_use" => %{
        "display" => true,
        "model_input" => true,
        "license" =>
          if(word == "gratitude", do: "CC-BY-4.0", else: "public-domain-text-attributed"),
        "rights_note" => source["rights"]
      }
    }

    item =
      Evidence.project(
        attrs,
        doc,
        for(n <- 0..(length(source["passages"]) - 1), do: ["passages", n])
      )

    {:ok,
     %{
       target: target,
       meanings: [%{"meaning_id" => id, "label" => lead["text"]}],
       items: [item],
       provider_statuses: %{
         "development" => version(),
         "fixed_lead" => "Read-only baseline excluded from eligible highlights; no discovery"
       }
     }}
  end

  def inventory(_), do: {:error, :unknown_development_case}
end
