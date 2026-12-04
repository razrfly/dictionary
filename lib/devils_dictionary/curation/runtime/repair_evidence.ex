defmodule DevilsDictionary.Curation.Runtime.RepairEvidence do
  @moduledoc """
  Ten source-backed, predeclared development cases. Never qualification holdouts.
  Pure projections from versioned bounded passages; no database, network or model.
  Expected dispositions are evaluator-only and never enter the evidence packet.
  """
  alias DevilsDictionary.Curation.{Digest, Evidence}

  @root Path.expand(
          "../../../../priv/curation/evaluation/development/source-faithful-v2",
          __DIR__
        )
  @files ~w(cases wordnet desire earthquake deception hope)
  @data Map.new(@files, fn name ->
          path = Path.join(@root, name <> ".json")
          Module.put_attribute(__MODULE__, :external_resource, path)
          {name, Jason.decode!(File.read!(path))}
        end)
  @version "source-faithful-development-v2"

  def pair_seed(index) when is_integer(index) and index >= 0, do: 318 + rem(index, 2)

  def version, do: @version
  def hash, do: Digest.term([@data, DevilsDictionary.Curation.Runtime.DevelopmentEvidence.hash()])
  def cases, do: @data["cases"]["cases"]

  def inventory(word) do
    case Enum.find(cases(), &(&1["word"] == word)) do
      nil ->
        {:error, :unknown_development_case}

      spec ->
        if word in ~w(war population accusation poverty patience),
          do: DevilsDictionary.Curation.Runtime.DevelopmentEvidence.inventory(word),
          else: {:ok, project(spec)}
    end
  end

  defp project(spec) do
    word = spec["word"]

    records =
      Enum.filter(@data["wordnet"]["records"], fn r ->
        r["word"] == word and (word == "war" or String.ends_with?(r["url"], spec["meaning"]))
      end)

    meanings = Enum.map(records, &%{"meaning_id" => meaning_id(&1), "label" => &1["gloss"]})
    items = Enum.flat_map(records, &lexical/1)
    items = if doc = @data[word], do: items ++ [passage(spec, doc)], else: items

    %{
      target: %{"word" => word},
      meanings: meanings,
      items: items,
      provider_statuses: %{
        "development" => @version <> "; pinned real sources, no live discovery"
      }
    }
  end

  defp meaning_id(record), do: "wordnet:" <> List.last(String.split(record["url"], "/"))

  defp lexical(r) do
    revision = %{
      "source" => "Open English WordNet 2025",
      "url" => r["url"],
      "record_sha256" => Digest.term(r)
    }

    base = %{
      "source" => "wordnet",
      "meaning_ids" => [meaning_id(r)],
      "revision" => revision,
      "source_url" => r["url"],
      "attribution" => r["attribution"] || r["source_name"],
      "observed_at" => @data["wordnet"]["observed_at"],
      "published_at" => nil,
      "expires_at" => nil,
      "status" => "ok",
      "source_genre" => "lexical_reference",
      "permitted_use" => %{
        "display" => true,
        "model_input" => true,
        "license" => r["license"],
        "license_url" => r["license_url"]
      }
    }

    definition =
      Evidence.project(
        Map.merge(base, %{
          "candidate_id" => meaning_id(r) <> ":definition",
          "kind" => "definition"
        }),
        r,
        [["gloss"]]
      )

    examples =
      r["examples"]
      |> Enum.with_index()
      |> Enum.map(fn {_example, n} ->
        Evidence.project(
          Map.merge(base, %{
            "candidate_id" => meaning_id(r) <> ":example:#{n}",
            "kind" => "quotation",
            "source_genre" => "dictionary_usage_example"
          }),
          r,
          [["examples", n, "text"]]
        )
      end)

    [definition | examples]
  end

  defp passage(spec, doc) do
    attrs = %{
      "candidate_id" => spec["required_candidate"],
      "source" => "development-primary-source",
      "kind" => "quotation",
      "source_genre" => spec["family"],
      "meaning_ids" => ["wordnet:" <> spec["meaning"]],
      "revision" => %{
        "dataset" => @version,
        "word" => spec["word"],
        "document_sha256" => doc["retrieval_sha256"],
        "passages_sha256" => Digest.term(doc["passages"])
      },
      "source_url" => doc["source_url"],
      "attribution" => doc["attribution"],
      "observed_at" => doc["observed_at"],
      "published_at" => doc["published_at"],
      "expires_at" => nil,
      "status" => "ok",
      "projection" => doc["projection"],
      "permitted_use" => %{"display" => true, "model_input" => true, "license" => doc["license"]}
    }

    Evidence.project(attrs, doc, for(n <- 0..(length(doc["passages"]) - 1), do: ["passages", n]))
  end
end
