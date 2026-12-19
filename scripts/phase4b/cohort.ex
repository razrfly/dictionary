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

  def read!(word), do: read!(word, :original)

  def read!(word, mode), do: elem(with_lead!(word, mode), 0)

  def with_lead!(word, mode) do
    true = word in words() and (mode == :rich or word in tl(words()))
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

          lead_ids =
            if mode == :rich and word != "nepotism" and
                 Application.get_env(:devils_dictionary, :pilot336, false) and lead_ids == [] do
              for %{lead: {:ok, :manual_fallback}, status: :ok, key: "content-" <> _ = id} <-
                    candidates.leads,
                  do: id
            else
              lead_ids
            end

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

          selected = shortlist(items, fn id -> Repo.get!(SenseRevision, id) end, word)

          items =
            if mode == :rich do
              active = Repo.query!("SELECT slug FROM sources WHERE active").rows |> List.flatten()
              selected = Enum.filter(selected, &(&1["source"] in active))

              wordnet =
                for d <- selected,
                    d["kind"] == "definition",
                    d["source"] == "wordnet",
                    rev = Repo.get!(SenseRevision, d["revision"]["id"]),
                    {example, n} <- Enum.with_index(rev.examples || []),
                    is_binary(example["text"]),
                    example["type"] in [nil, "example"],
                    attrs =
                      Map.merge(d, %{
                        "kind" => "example",
                        "candidate_id" => "wordnet-use-#{rev.id}-#{n}",
                        "pilot_role" => "wordnet_usage"
                      }),
                    {:ok, e} <- [
                      Evidence.project_exact(attrs, %{"examples" => rev.examples}, [
                        ["examples", n, "text"]
                      ])
                    ],
                    Evidence.status(e, meanings, now) == "ok",
                    do: e

              selected =
                selected ++ Enum.take(Enum.uniq_by(wordnet, &hd(&1["spans"])["sha256"]), 1)

              quotes =
                for q <- items,
                    q["source"] in active,
                    q["kind"] == "quotation",
                    q["source"] == "wiktionary",
                    Regex.match?(~r/\b(?:1[0-9]{3}|20[0-9]{2})\b/, q["attribution"] || ""),
                    Enum.any?(
                      selected,
                      &(&1["kind"] == "definition" and
                          DevilsDictionary.PrivatePilot.Runner.paired?(&1, q))
                    ),
                    do: Map.put(q, "pilot_role", "dated_usage")

              news = if "guardian" in active, do: news(word, now), else: []
              selected ++ Enum.take(quotes, 2) ++ news
            else
              selected
            end

          ids = Enum.uniq(Enum.flat_map(items, & &1["meaning_ids"]))
          true = length(items) == length(Enum.uniq_by(items, & &1["candidate_id"]))

          inventory = %{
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
                    "pilot_word:" <> _ -> word
                    "lexeme:" <> _ -> word
                    "sense_revision:" <> n -> Repo.get!(SenseRevision, String.to_integer(n)).gloss
                  end

                %{"meaning_id" => id, "label" => label}
              end)
          }

          {inventory, lead}
        end)

      inv
    after
      Repo.put_dynamic_repo(old)
    end
  end

  defp news(word, now) do
    old = Repo.put_dynamic_repo(PilotNews)

    try do
      expected =
        if Application.get_env(:devils_dictionary, :pilot336, false),
          do: "devils_dictionary_testp336fresh",
          else: "devils_dictionary_testp5fresh25"

      [[^expected, "7693849764459364596", "on"]] =
        Repo.query!(
          "SELECT current_database(),system_identifier::text,current_setting('transaction_read_only') FROM pg_control_system()"
        ).rows

      case Lexicon.lookup(word) do
        %{lexemes: []} ->
          []

        nil ->
          []

        {:error, _} ->
          []

        lookup ->
          page = Lexicon.WordPage.build(lookup, viewer: :public)
          ^word = page.headword.lemma
          inv = Candidates.evidence_for_page(page)
          %{"word" => ^word, "lexeme_ids" => [id]} = inv.target

          inv.items
          |> Enum.filter(fn i ->
            i["source"] == "guardian" and i["meaning_ids"] == ["lexeme:#{id}"] and
              Evidence.status(i, i["meaning_ids"], now) == "ok" and
              DevilsDictionary.PrivatePilot.Runner.current_news?(i, now) and
              Enum.any?(i["spans"], fn span ->
                Regex.match?(
                  Regex.compile!("\\b" <> Regex.escape(word) <> "\\b", "iu"),
                  span["text"]
                )
              end)
          end)
          |> Enum.sort_by(& &1["published_at"], :desc)
          |> Enum.uniq_by(& &1["source_url"])
          |> Enum.take(2)
          |> Enum.map(fn i ->
            Map.merge(i, %{
              "source_meaning_ids" => i["meaning_ids"],
              "meaning_ids" => ["pilot_word:" <> word]
            })
          end)
      end
    after
      Repo.put_dynamic_repo(old)
    end
  end

  # Private pilot only. Shortlist before token budgeting so record IDs cannot
  # crowd out common meanings. Dictionary order is a proxy, not a usage count.
  def shortlist(items, lookup, word) do
    examples = Enum.filter(items, &(&1["kind"] == "example"))

    definitions =
      for item <- items,
          item["kind"] == "definition",
          item["source"] in ~w(wiktionary wordnet),
          %{"table" => "sense_revisions", "id" => id} <- [item["revision"]],
          rev = lookup.(id),
          not Enum.any?(
            rev.tags || [],
            &(&1 in ~w(form-of alt-of obsolete archaic abbreviation acronym initialism ellipsis rare dated))
          ),
          not Regex.match?(
            ~r/^(plural|singular|ellipsis|abbreviation|acronym|alternative spelling|past participle) of /i,
            rev.gloss
          ) do
        terms =
          rev.gloss
          |> String.downcase()
          |> String.split(~r/[^a-z]+/, trim: true)
          |> Enum.reject(
            &(&1 == word or String.length(&1) < 5 or
                &1 in ~w(which their having being other someone something especially often person about through where matter particular other state))
          )
          |> MapSet.new()

        uses = Enum.filter(examples, &DevilsDictionary.PrivatePilot.Runner.paired?(item, &1))

        %{
          item: item,
          terms: terms,
          uses: uses,
          pos: rev.position,
          specialist: (rev.topics || []) != []
        }
      end

    ranked =
      Enum.sort_by(definitions, fn d ->
        # Prefer independent corroboration of the same term over scattered word overlap.
        shared =
          for other <- definitions,
              other.item["source"] != d.item["source"],
              term <- MapSet.intersection(d.terms, other.terms),
              do: term

        repeated = shared |> Enum.frequencies() |> Map.values() |> Enum.max(fn -> 0 end)
        gloss = hd(d.item["spans"])["text"]
        dependent = Regex.match?(~r/\b(this kind|such a|the title of|of this type)\b/i, gloss)
        concise = MapSet.size(d.terms) < 2
        sentence = Enum.any?(d.uses, &DevilsDictionary.PrivatePilot.Runner.sentence?/1)

        illustrated =
          repeated > 0 and Regex.match?(~r/\b(including|for example|such as)\b/i, gloss)

        {d.specialist, dependent, not sentence, d.pos > 4, concise, not illustrated, -repeated,
         d.pos, -length(shared), d.item["candidate_id"]}
      end)

    # Reserve one slot per dictionary, then fill a third in priority order.
    primary = Enum.uniq_by(ranked, & &1.item["source"])
    choices = (primary ++ ranked) |> Enum.uniq_by(& &1.item["candidate_id"]) |> Enum.take(3)
    chosen = Enum.filter(ranked, &(&1 in choices))

    uses =
      chosen
      |> Enum.flat_map(& &1.uses)
      |> Enum.sort_by(&(!DevilsDictionary.PrivatePilot.Runner.sentence?(&1)))
      |> Enum.take(2)

    Enum.map(chosen, & &1.item) ++ uses
  end
end
