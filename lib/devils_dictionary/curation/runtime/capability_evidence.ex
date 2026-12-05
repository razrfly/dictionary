defmodule DevilsDictionary.Curation.Runtime.CapabilityEvidence do
  @moduledoc "Hash-pinned six-case development inventory. No expected answers, network or inference."
  alias DevilsDictionary.Curation.{Digest, Evidence}
  @path "/Volumes/LLM Models/dictionary/private/phase4-capability-v1/dataset-v2.json"
  @sha "1b6f5087de30454fbc1770dc31aa592abebf9c18c404c03517aaff2935339068"
  def version, do: "capability-development-v2"
  def hash, do: @sha
  def cases, do: data()["cases"] |> Enum.map(&Map.take(&1, ~w(word persona fresh)))

  def inventory(word) do
    d = data()

    case Enum.find(d["cases"], &(&1["word"] == word)) do
      nil ->
        {:error, :unknown_development_case}

      spec ->
        id = spec["meaning_id"]

        target = %{
          "word" => word,
          "fixed_lead" => %{
            "text" => spec["fixed_lead"],
            "meaning_id" => id,
            "source_url" => spec["wordnet_url"],
            "attribution" => "Open English WordNet 2025, CC BY 4.0",
            "role" => "fixed read-only lead, not eligible for selection"
          }
        }

        attrs = %{
          "candidate_id" => "capability:" <> word <> "primary",
          "meaning_ids" => [id],
          "source" => "capability-development-primary",
          "kind" => spec["kind"],
          "source_genre" => spec["source_genre"],
          "source_url" => spec["source_url"],
          "attribution" => spec["attribution"],
          "observed_at" => d["observed_at"],
          "published_at" => spec["published_at"],
          "expires_at" => nil,
          "status" => "ok",
          "revision" => %{"dataset" => version(), "source_sha256" => Digest.term(spec)},
          "projection" =>
            "Exact complete bounded passages; whitespace-only layout normalization; no silent truncation",
          "permitted_use" => %{
            "display" => true,
            "model_input" => true,
            "license" => spec["rights"]
          }
        }

        {:ok, item} =
          Evidence.project_exact(
            attrs,
            spec,
            for(i <- 0..(length(spec["passages"]) - 1), do: ["passages", i])
          )

        {:ok,
         %{
           target: target,
           meanings: [%{"meaning_id" => id, "label" => spec["fixed_lead"]}],
           items: [item],
           provider_statuses: %{
             "development" => version(),
             "fixed_lead" => "Read-only; no discovery or publication"
           }
         }}
    end
  end

  defp data do
    bytes = File.read!(@path)
    if Digest.sha256(bytes) != @sha, do: raise("capability fixture hash changed")
    Jason.decode!(bytes)
  end
end
