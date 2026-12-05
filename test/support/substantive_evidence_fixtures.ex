defmodule DevilsDictionary.SubstantiveEvidenceFixtures do
  @moduledoc "Synthetic evidence only; no fabricated quotations attributed to real people."
  alias DevilsDictionary.Curation.Evidence

  def now, do: :persistent_term.get({__MODULE__, :now}, DateTime.utc_now())

  def cohort,
    do:
      ~w(nepotism greed war love coward patience justice truth hope bestiality corruption scandal)

  def item(id, kind, source, text, overrides \\ %{}) do
    attrs =
      Map.merge(
        %{
          "candidate_id" => id,
          "kind" => kind,
          "source" => source,
          "meaning_ids" => ["sense:fixture"],
          "revision" => %{"table" => "fixture", "id" => id},
          "source_url" => "https://example.org/evidence/" <> id,
          "published_at" => nil,
          "observed_at" => DateTime.to_iso8601(DateTime.add(now(), -3600)),
          "expires_at" => DateTime.to_iso8601(DateTime.add(now(), 82_800)),
          "status" => "ok",
          "attribution" => "Synthetic fixture author",
          "permitted_use" => %{
            "display" => true,
            "model_input" => true,
            "license" => "synthetic_test"
          }
        },
        overrides
      )

    Evidence.project(attrs, %{"text" => text}, [["text"]])
  end

  def inventory(term \\ "nepotism") do
    %{
      target: %{"word" => term},
      meanings: [%{"meaning_id" => "sense:fixture", "label" => "Fixture meaning of " <> term}],
      items: [
        item(
          "ud",
          "definition",
          "urban-dictionary",
          "Synthetic crowd definition describing preferential treatment of relatives."
        ),
        item(
          "wikt",
          "definition",
          "wiktionary",
          "Synthetic lexical definition describing favoritism to relatives."
        ),
        item(
          "quote",
          "quotation",
          "fixture-corpus",
          "Synthetic quotation: public office should not be inherited."
        ),
        item(
          "news",
          "news",
          "fixture-news",
          "The fictional council reported an investigation into appointments of relatives.",
          %{"published_at" => "2026-12-03T10:00:00Z"}
        ),
        item(
          "visual",
          "visual",
          "fixture-art",
          "The synthetic image description depicts a queue bypassed by a relative of the official."
        )
      ],
      provider_statuses: [%{"source" => "optional-provider", "status" => "unavailable"}]
    }
  end
end
