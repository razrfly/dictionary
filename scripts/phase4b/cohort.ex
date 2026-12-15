defmodule DevilsDictionary.PrivatePilot.Cohort do
  @moduledoc "Private installed English corpus. No source requests or inference."
  alias DevilsDictionary.{Repo, Lexicon, PrivatePanel}
  alias DevilsDictionary.Curation.{Candidates, Evidence, EvidenceInventory, Digest}
  alias DevilsDictionary.Registry.SenseRevision

  def words, do: PrivatePanel.pilot()

  def stage(word) do
    case Enum.find_index(words(), &(&1 == word)) do
      0 -> 1
      i when i in 1..4 -> 5
      i when i in 5..24 -> 25
    end
  end

  def read!(word) do
    true = word in tl(words())
    old = Repo.put_dynamic_repo(Corpus)

    try do
      {:ok, inv} =
        Repo.transaction(fn ->
          Repo.query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")

          [["devils_dictionary_v2", "7693849764459364596"]] =
            Repo.query!(
              "select current_database(),system_identifier::text from pg_control_system()"
            ).rows

          page = Lexicon.lookup(word) |> Lexicon.WordPage.build(viewer: :public)
          ^word = page.headword.lemma
          candidates = Candidates.for_page(page, evidence_only: true)
          now = DateTime.utc_now()
          records = EvidenceInventory.corpus(candidates, now)

          meanings =
            Enum.map(candidates.scope.ids, &"lexeme:#{&1}") ++
              for %{kind: :sense_definition, status: :ok, spec: spec} <- candidates.highlights,
                  do: "sense_revision:#{spec.sense_revision_id}"

          lead_ids = for %{lead: {:ok, :priority_source}, key: id} <- candidates.leads, do: id

          lead =
            Enum.find(
              records,
              &(&1["candidate_id"] in lead_ids and
                  Evidence.status(&1, meanings, now, :display) == "ok")
            )

          items =
            for item <- records,
                item["candidate_id"] not in lead_ids,
                Evidence.status(item, meanings, now, :display) == "ok",
                Evidence.status(item, meanings, now) == "ok",
                do: item

          ids = Enum.uniq(Enum.flat_map(items, & &1["meaning_ids"]))
          true = length(items) == length(Enum.uniq_by(items, & &1["candidate_id"]))

          %{
            target: %{
              "word" => word,
              "language" => "en",
              "fixed_lead_id" => lead && lead["candidate_id"],
              "lead_hash" => Digest.term(lead)
            },
            items: items,
            provider_statuses: [],
            meanings:
              Enum.map(ids, fn id ->
                label =
                  case id do
                    "lexeme:" <> _ -> word
                    "sense_revision:" <> n -> Repo.get!(SenseRevision, String.to_integer(n)).gloss
                  end

                %{"meaning_id" => id, "label" => label}
              end)
          }
        end)

      inv
    after
      Repo.put_dynamic_repo(old)
    end
  end
end
