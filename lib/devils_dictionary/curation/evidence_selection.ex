defmodule DevilsDictionary.Curation.EvidenceSelection do
  @moduledoc """
  Structural evidence-selection contract for later ballots. It labels an
  interpretation, never writes a factual claim and is not a semantic verifier.
  """
  alias DevilsDictionary.Curation.Runtime.EvidencePacket
  alias DevilsDictionary.Curation.FactCoverage

  @abstention_codes ~w(no_relevant_sense insufficient_support redundant_only misleading_context no_candidates)

  @ratings %{
    "core_definition" => 3,
    "useful_example" => 2,
    "current_context" => 1,
    "redundant" => 0,
    "weak_support" => 0,
    "off_topic" => 0,
    "uncertain" => 0
  }

  def rating(code) do
    score = Map.fetch!(@ratings, code)

    decision =
      cond do
        score > 0 -> :yes
        code == "uncertain" -> :abstain
        true -> :no
      end

    {decision, score}
  end

  def schema do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["decision", "selected"],
      "properties" => %{
        "decision" => %{"enum" => ["select", "abstain"]},
        "selected" => %{
          "type" => "array",
          "maxItems" => 24,
          "items" => %{
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["candidate_id", "meaning_id", "evidence_ids", "relation", "reason"],
            "properties" => %{
              "candidate_id" => %{"type" => "string"},
              "meaning_id" => %{"type" => "string"},
              "evidence_ids" => %{
                "type" => "array",
                "minItems" => 1,
                "uniqueItems" => true,
                "items" => %{"type" => "string"}
              },
              "relation" => %{"enum" => ["literal", "reported_event", "editorial_analogy"]},
              "reason" => %{"type" => "string", "minLength" => 1, "maxLength" => 200}
            }
          }
        }
      }
    }
  end

  @doc "The same contract with exact visible IDs constraining structured generation."
  def schema(%{packet: packet}), do: schema(packet)

  def schema(%{"candidates" => candidates}) do
    base = schema()

    if candidates == [] do
      base
      |> put_in(["properties", "decision", "enum"], ["abstain"])
      |> put_in(["properties", "selected", "maxItems"], 0)
    else
      props = ["properties", "selected", "items", "properties"]

      base
      |> put_in(props ++ ["candidate_id", "enum"], Enum.map(candidates, & &1["candidate_id"]))
      |> put_in(
        props ++ ["meaning_id", "enum"],
        candidates |> Enum.flat_map(& &1["meaning_ids"]) |> Enum.uniq()
      )
      |> put_in(
        props ++ ["evidence_ids", "items", "enum"],
        candidates |> Enum.flat_map(& &1["spans"]) |> Enum.map(& &1["evidence_id"]) |> Enum.uniq()
      )
    end
  end

  def schema(input, "evidence-selection-v22") do
    items = Map.get(input, :packet, input)["candidates"]

    fields =
      Map.new(items, fn c ->
        {c["candidate_id"],
         %{
           "type" => "object",
           "additionalProperties" => false,
           "required" => ~w(meaning_id verdict),
           "properties" => %{
             "meaning_id" => %{"enum" => c["meaning_ids"]},
             "verdict" => %{"enum" => Enum.sort(Map.keys(@ratings))}
           }
         }}
      end)

    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => Enum.map(items, & &1["candidate_id"]),
      "properties" => fields
    }
  end

  def schema(input, "evidence-selection-v21") do
    packet = Map.get(input, :packet, input)
    base = schema(packet, "evidence-selection-v14")

    codes =
      if packet["candidates"] == [],
        do: ["no_candidates"],
        else: List.delete(@abstention_codes, "no_candidates")

    add_code = fn branch ->
      branch
      |> update_in(["required"], &(&1 ++ ["abstention_reason"]))
      |> put_in(["properties", "abstention_reason"], %{"type" => "string", "enum" => codes})
    end

    case base do
      %{"oneOf" => [yes, no]} -> %{"oneOf" => [yes, add_code.(no)]}
      no -> add_code.(no)
    end
  end

  # Private panel v20. Require an editorial reason on either path. A news
  # assessment is separate from endorsement and cannot contribute a vote.
  def schema(input, "evidence-selection-v20") do
    packet = Map.get(input, :packet, input)
    base = schema(packet, "evidence-selection-v14")
    names = note_fields(packet)

    branches =
      for branch <- Map.get(base, "oneOf", [base]) do
        [decision] = branch["properties"]["decision"]["enum"]

        Enum.reduce(names.(decision), branch, fn key, acc ->
          acc
          |> update_in(["required"], &(&1 ++ [key]))
          |> put_in(["properties", key], %{
            "type" => "string",
            "minLength" => 16,
            "maxLength" => 200
          })
        end)
      end

    if length(branches) == 1, do: hd(branches), else: %{"oneOf" => branches}
  end

  def schema(packet, v) when v in ~w(pilot-v5 pilot-v7 pilot-v8),
    do: DevilsDictionary.Curation.RankedBallot.schema(packet)

  def schema(packet, version) when version in ~w(pilot-v2 pilot-v3 pilot-v4),
    do: DevilsDictionary.Curation.CompactBallot.schema(packet)

  def schema(packet, "pilot-v1") do
    case schema(packet, "evidence-selection-v17") do
      %{"oneOf" => [select, abstain]} ->
        %{
          "oneOf" => [
            put_in(select, ["properties", "selected", "maxItems"], 6) |> complete_reason_schema(),
            abstain
          ]
        }

      other ->
        other
    end
  end

  def schema(packet, "evidence-selection-v14"), do: schema(packet, "evidence-selection-v13")

  # V15 keeps the existing native length/shape contract. Candidate-ID uniqueness
  # is a cross-item application invariant; uniqueItems alone cannot express it.
  def schema(packet, "evidence-selection-v19"), do: schema(packet, "evidence-selection-v17")

  def schema(packet, "evidence-selection-v18"),
    do: packet |> schema("evidence-selection-v17") |> FactCoverage.schema()

  def schema(packet, "evidence-selection-v17"), do: schema(packet, "evidence-selection-v16")
  def schema(packet, "evidence-selection-v16"), do: schema(packet, "evidence-selection-v15")
  def schema(packet, "evidence-selection-v15"), do: schema(packet, "evidence-selection-v13")

  # V13 matches the unchanged validator's candidate-kind relation restrictions.
  def schema(frozen, "evidence-selection-v13") do
    packet = if Map.has_key?(frozen, :packet), do: frozen.packet, else: frozen
    schema = schema(packet, "evidence-selection-v10")

    if packet["candidates"] == [] do
      schema
    else
      [selected, abstained] = schema["oneOf"]
      choices = get_in(selected, ["properties", "selected", "items", "oneOf"])

      choices =
        Enum.zip(choices, packet["candidates"])
        |> Enum.map(fn {choice, candidate} ->
          relations =
            if candidate["kind"] == "news",
              do: ~w(literal reported_event editorial_analogy),
              else: ~w(literal editorial_analogy)

          put_in(choice, ["properties", "relation", "enum"], relations)
        end)

      %{
        "oneOf" => [
          put_in(selected, ["properties", "selected", "items", "oneOf"], choices),
          abstained
        ]
      }
    end
  end

  def schema(packet, "evidence-selection-v12"), do: schema(packet, "evidence-selection-v10")

  def schema(packet, "evidence-selection-v11") do
    packet
    |> schema("evidence-selection-v10")
    |> complete_reason_schema()
  end

  @doc "V2 enforces the existing decision/selection invariant during generation too."
  def schema(packet, "evidence-selection-v1"), do: schema(packet)

  def schema(packet, contract)
      when contract in ~w(evidence-selection-v2 evidence-selection-v3 evidence-selection-v4 evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10) do
    packet = if Map.has_key?(packet, :packet), do: packet.packet, else: packet
    base = schema(packet)

    selected =
      base
      |> put_in(["properties", "decision", "enum"], ["select"])
      |> put_in(["properties", "selected", "minItems"], 1)

    selected =
      if contract in ~w(evidence-selection-v3 evidence-selection-v4 evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10) and
           packet["candidates"] != [] do
        choices =
          Enum.map(packet["candidates"], fn candidate ->
            item = base["properties"]["selected"]["items"]

            item
            |> put_in(["properties", "candidate_id", "enum"], [candidate["candidate_id"]])
            |> put_in(["properties", "meaning_id", "enum"], candidate["meaning_ids"])
            |> put_in(
              ["properties", "evidence_ids", "items", "enum"],
              Enum.map(candidate["spans"], & &1["evidence_id"])
            )
            |> then(fn schema ->
              if contract in ~w(evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10),
                do:
                  put_in(
                    schema,
                    ["properties", "evidence_ids", "maxItems"],
                    length(candidate["spans"])
                  ),
                else: schema
            end)
          end)

        put_in(selected, ["properties", "selected", "items"], %{"oneOf" => choices})
      else
        selected
      end

    selected =
      if contract in ~w(evidence-selection-v4 evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10),
        do: put_in(selected, ["properties", "selected", "maxItems"], 3),
        else: selected

    abstained =
      base
      |> put_in(["properties", "decision", "enum"], ["abstain"])
      |> put_in(["properties", "selected"], %{"type" => "array", "maxItems" => 0})

    if packet["candidates"] == [], do: abstained, else: %{"oneOf" => [selected, abstained]}
  end

  defp complete_reason_schema(%{"properties" => props} = node) do
    props =
      if Map.has_key?(props, "reason"),
        do: Map.update!(props, "reason", &Map.put(&1, "pattern", "^.*[.!?][\"”’']?$")),
        else: props

    node
    |> Map.put("properties", props)
    |> Map.new(fn {k, v} -> {k, complete_reason_schema(v)} end)
  end

  defp complete_reason_schema(node) when is_map(node),
    do: Map.new(node, fn {k, v} -> {k, complete_reason_schema(v)} end)

  defp complete_reason_schema(node) when is_list(node),
    do: Enum.map(node, &complete_reason_schema/1)

  defp complete_reason_schema(node), do: node

  @doc "Versioned development guidance; historical requests remain byte-for-byte unchanged."
  def guide_messages(messages, v) when v in ~w(pilot-v5 pilot-v7 pilot-v8),
    do: DevilsDictionary.Curation.RankedBallot.guide(messages, v)

  def guide_messages(messages, "pilot-v4") do
    [system, user] = DevilsDictionary.Curation.CompactBallot.guide(messages)

    edit = """
    Make a short shortlist. Compare the candidates BEFORE filling the slots.
    Start with every slot null. Retain the single clearest ordinary definition.
    Skip every competing gloss. Prefer one natural example and only one or two
    additional passages with different, concrete insights. Aim for three or
    four choices when justified. Fewer or none is fine. Never fill a quota.
    Use null for weak, interchangeable or merely topical material. For each
    retained passage explain the specific detail that earns its place.
    Label figurative extensions editorial_analogy. Distinguish reported claims
    from established facts. Do not copy source sentences or invent motives.
    """

    [%{system | content: system.content <> "\n" <> edit}, user]
  end

  def guide_messages(messages, version) when version in ~w(pilot-v2 pilot-v3),
    do: DevilsDictionary.Curation.CompactBallot.guide(messages)

  def guide_messages([system, user], "pilot-v1") do
    instruction = """
    Private dictionary selection. Choose the most useful ordinary definition, a matching
    sentence, and complementary quotations or recent usage when justified. Select up to
    six unique candidates, or abstain with an empty list. Apply your editorial lens.
    Each reason explains why this evidence helps the reader, in a short complete
    sentence of at most 200 characters. Never add unsupported facts or repeat a headline.
    The page supplies citations. Never turn an allegation into fact or omit a denial.
    Reject product names, incidental mentions and mismatched senses. Keep the fixed lead
    out of the ballot. Use reported_event only for news. Use the exact IDs provided.
    """

    [%{system | content: system.content <> "\n" <> instruction}, user]
  end

  def guide_messages([system, user], "evidence-selection-v6") do
    guidance = """

    Explanation contract v6:
    Write one short, complete sentence per reason, preferably under 120 characters;
    the 200-character limit is a ceiling, not a target. Finish with sentence punctuation.
    Explain the editorial value using only the cited passages. Do not add causes,
    motives, facts, outcomes or certainty absent from them. A dictionary usage example
    illustrates usage; it is not a verified historical event or news report.
    Preserve the distinction between an armed-conflict sense and a figurative campaign.
    Do not call a campaign nonviolent unless the source says so. Label interpretation
    as interpretation. Prefer a small useful selection; abstain if none serves the lens.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v7") do
    [system, user] = guide_messages(messages, "evidence-selection-v6")

    guidance = """

    Explanation contract v7: candidate-local support.
    Every factual clause and comparison in a reason must be supported by that
    selection's cited spans, not by uncited candidates or your background knowledge.
    Describe what this passage actually says and why that matters to the lens.
    Do not substitute a comparison between dictionary senses for the passage's
    concrete content. Do not invent example phrases, events or other comparisons.
    When a passage itself juxtaposes praise with harm, explain that internal contrast;
    preserve its fictional/satirical status. A fluent unsupported reason is a failure.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages([system, user], "evidence-selection-v8") do
    guidance = """

    Explanation contract v8:
    Each reason is one complete sentence, preferably under 120 characters, at most
    200. End with sentence punctuation. Describe a specific detail in this choice's
    cited spans and its editorial significance. Every factual clause must be grounded
    in those spans. Prefer a brief exact phrase to an expansive paraphrase.
    Dictionary definitions and usage examples establish meaning or usage only; they
    establish no facts about real campaigns, motives, violence or consequences.
    Fiction depicts; satire mocks or juxtaposes. Neither documents a real event.
    Do not infer nonviolence from figurative usage. Do not compare unrelated senses
    or import examples from other candidates. A reason may interpret a contrast
    actually present within its cited passage, preserving its source genre.
    A selected item must serve the dossier, not fill a quota or repeat the fixed lead.
    Abstain if no useful source-grounded explanation can be given.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v9") do
    [system, user] = guide_messages(messages, "evidence-selection-v8")

    guidance = """

    Calibrated source-genre examples (style guidance, never extra source facts):
    Fiction: say 'the slaughter depicted in the passage', not 'documented butchery'.
    Usage: say 'figurative contrast', not 'non-violent contrast' unless a cited span
    explicitly establishes nonviolence. Do not invent historical certainty from fiction.
    Preserve estimates: 'might', 'about' and allegations must not become exact facts.
    These examples do not authorize any selection; the actual cited spans must support
    the reason. Keep the final explanation short and complete.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages([system, user], "evidence-selection-v10") do
    guidance = """

    Source-faithful explanation contract v10:
    Give one complete sentence of at most 200 characters. Explain the value of the
    selected passage, not facts imported from memory. Each factual clause must be
    supported by that selection's cited spans, including the status of the claim.
    Preserve SOURCE GENRE and ATTRIBUTION: fiction depicts; a speech promises;
    a statistical report estimates; an accusation alleges; a denial is a speaker's
    denial. None becomes an independently established historical fact merely by
    being quoted. Identify whose assertion it is when that distinction matters.
    Preserve ESTIMATES AND UNCERTAINTY: keep 'about', 'estimated', 'might', confidence
    or sampling qualifications with quantities, or omit the quantity rather than
    making it certain. A pledge is not a completed result. An allegation plus a
    denial establishes a dispute, not guilt or exoneration. Keep both positions
    when summarizing their dispute. Figurative usage proves neither methods nor
    nonviolence. Do not turn a source's self-description into a neutral finding.
    If a faithful explanation cannot fit, narrow it or abstain; never strip its
    attribution or uncertainty to fit the limit. No quota, invented motives or
    background knowledge may supply missing evidence. Finish the sentence.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages([system, user], "evidence-selection-v11") do
    guidance = """

    Source-faithful explanation contract v11:
    Select only material that adds editorial value under this dossier. Give one short,
    complete sentence per selection (prefer under 120 characters, maximum 200).
    Describe the cited passage's concrete content and why it matters to this lens.
    Avoid procedural padding about testing definitions, grounding words or bare opinion.
    Preserve the source frame: who speaks, in what genre, and with what uncertainty.
    Fiction depicts, satire juxtaposes, a definition defines, and a usage example
    illustrates usage; none establishes a particular historical occurrence.
    A report's estimate remains an estimate, including material uncertainty. Attribute
    a speaker's account to that speaker. Allegations and denials establish a dispute,
    not guilt or exoneration; preserve both when describing that dispute.
    A declaration or pledge establishes an intention, not implementation or success.
    Figurative usage does not establish literal methods. Each side of a contrast must
    appear in this selection's cited spans. No background facts or invented motives.
    Narrow the claim or select less when faithful explanation would exceed the limit.
    Abstain if no useful source-faithful selection is possible. Finish with punctuation.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v12"),
    do: guide_messages(messages, "evidence-selection-v11")

  def guide_messages(messages, "evidence-selection-v13"),
    do: guide_messages(messages, "evidence-selection-v11")

  def guide_messages([system, user], "evidence-selection-v22") do
    guidance = """
    Judge EVERY record on its own merits for a dictionary reader, through your editorial lens. Use the candidate ID as key, its closest supplied meaning_id and one verdict. Your judgment covers the whole cited record. There is no quota.
    Endorse a reliable plain gloss as core_definition, a distinct illustration of usage as useful_example, or a dated, attributable contemporary application as current_context. A satirical lead does not replace a literal definition. Check the date and genre of news. Opinion illustrates usage, never proves allegations.
    Reject with redundant if nothing is added, weak_support for unsupported claims or unreliable origins, off_topic for the wrong subject. Abstain with uncertain only if you cannot decide for this record. Judge each even when another record fails.
    """

    [%{system | content: system.content <> "\n" <> guidance}, user]
  end

  def guide_messages([system, user], "evidence-selection-v21") do
    guidance = """
    Select 1–3 distinct useful records. Prefer one reliable plain definition alongside the fixed satire. Use your lens to judge examples. For news, check date, genre and attribution. A recent opinion can illustrate usage without proving an allegation. Select it only if it adds a distinct example. Avoid unsupported crowd etymology.
    For each choice cite exact supplied IDs and explain its value in one short sentence ending with a period. No extra fields.
    Only if nothing helps, abstain with selected [] and one abstention_reason code. Choose no_relevant_sense for wrong meanings, insufficient_support for weak evidence, redundant_only for duplicates of the lead, misleading_context for misleading examples, no_candidates for an empty packet.
    """

    [%{system | content: system.content <> "\n" <> guidance}, user]
  end

  def guide_messages([system, user], "evidence-selection-v20") do
    packet = Jason.decode!(user.content)
    news = for item <- packet["candidates"], item["kind"] == "news", do: item["candidate_id"]

    review =
      if news == [],
        do: "",
        else: """
        Assess the news candidates #{Enum.join(news, ", ")}. In news_review give the specific reason to include or omit recent coverage. Use publication date, attribution, genre and relevance to this sense. Recent commentary can illustrate contemporary usage, not establish guilt or prove a poll. If it earns a place, select its ID as well. Never include a record merely for recency.
        """

    guidance = """
    Edit a dictionary page for a reader. Apply your lens to priorities, not as a veto on clear definitions. A fixed satirical lead is not a literal gloss. First look for one dependable plain definition that clarifies the meaning. Then look for distinct applications that add understanding today. Choose up to three useful records independently. Do not duplicate glosses. Do not use a crowd submission to establish an origin. Keep allegations separate from facts and mark analogies.
    #{review}
    For every selection write one specific sentence explaining the benefit to this reader, under 150 characters ending in a period. Use exact evidence IDs and only supplied facts. If none qualifies, abstain with an empty list and an abstention_reason stating the strongest available option and what it lacks. Every explanation must be a complete sentence ending in a period.
    """

    [%{system | content: system.content <> "\n" <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v14"),
    do: guide_messages(messages, "evidence-selection-v11")

  def guide_messages(messages, "evidence-selection-v19") do
    [system, user] = guide_messages(messages, "evidence-selection-v17")

    guidance = """

    Select the supplied evidence IDs that support your explanation. The application
    looks up their citations. Write only your editorial reason in the reason field.
    For dialogue, name each speaker and what each asks for. For a dispute, keep
    the allegation and the reply distinct. For a reported measurement, write
    the publisher, original publication year, subject, value, units and precision
    together. A publisher reports a result. Do not infer the researchers' employer.
    Include both sides even when that takes more than 20 words, within 200 characters.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v18") do
    [system, user] = guide_messages(messages, "evidence-selection-v17")

    guidance = """

    Before writing the reason, fill facts in evidence_ids order. For each cited
    span give one role and a short distinctive anchor copied from that span.
    Use each anchor in the sentence. Keep both voices or both claim and reply,
    citing both spans when needed. Preserve the subject, value, unit, date and
    uncertainty of a measurement together. Name speakers and distinguish genre.
    Drop filler before dropping facts. Abstain if essential facts cannot fit.
    An anchor alone is not an explanation. The lens still decides relevance.
    """

    [%{system | content: system.content <> guidance}, user]
  end

  def guide_messages(messages, "evidence-selection-v17") do
    [system, user] = guide_messages(messages, "evidence-selection-v16")

    roles = """

    Write the reason as one short sentence, aiming for 12–20 words.
    Meaning labels and the fixed lead identify the sense only. They are never
    a speaker’s words or evidence for a claim.
    Evidence comes only from the cited spans. Start with the speaker or source
    and the decisive fact. Keep any estimate, unit and uncertainty together
    before adding context. Attribute each side of a contrast to its own voice.
    Interpretation is your explanation of why those details matter. Express it
    through the contrast itself, without copying a definition or naming the lens.
    Prefer concise paraphrase. Quote only exact words in a cited span.
    Cut background first. If essential facts cannot fit, abstain.
    """

    [%{system | content: system.content <> roles}, user]
  end

  def guide_messages(messages, "evidence-selection-v16"),
    do: guide_messages(messages, "evidence-selection-v15")

  def guide_messages(messages, "evidence-selection-v15") do
    [system, user] = guide_messages(messages, "evidence-selection-v11")

    clarification = """

    Selection contract v15:
    Select each candidate_id at most once, even if it has several meanings or spans.
    Combine supporting evidence IDs in that one selection; choose one supplied meaning.
    The unchanged 200-character ceiling counts Unicode code points in the entire
    reason, including whitespace. It is not a byte or token limit. Keep it short
    and complete; do not omit source attribution or uncertainty to fit.
    """

    [%{system | content: system.content <> clarification}, user]
  end

  def guide_messages(messages, _historical_contract), do: messages

  @doc "V14 requires explicit normal completion; historical acceptance stays unchanged."
  def completion_diagnostics(response, version)
      when version in ~w(pilot-v1 pilot-v2 pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8),
      do: completion_diagnostics(response, "evidence-selection-v17")

  def completion_diagnostics(response, contract)
      when contract in ~w(evidence-selection-v14 evidence-selection-v15 evidence-selection-v16 evidence-selection-v17 evidence-selection-v18 evidence-selection-v19 evidence-selection-v20 evidence-selection-v21 evidence-selection-v22) do
    cond do
      response["done"] != true -> ["generation_not_done"]
      response["done_reason"] == "length" -> ["output_limit"]
      response["done_reason"] != "stop" -> ["unknown_generation_stop"]
      true -> []
    end
  end

  def completion_diagnostics(_response, _historical_contract), do: []

  @doc "Content-free diagnostic codes; never returns generated prose or unknown IDs."
  def diagnostics(output, frozen, inventory, now) do
    cond do
      EvidencePacket.verify(frozen, inventory, now) != :ok ->
        ["packet_stale"]

      not shape?(output) ->
        ["output_shape"]

      output["decision"] == "abstain" != (output["selected"] == []) ->
        ["decision_inconsistent"]

      length(Enum.uniq_by(output["selected"], &{&1["candidate_id"], &1["meaning_id"]})) !=
          length(output["selected"]) ->
        ["duplicate_selection"]

      true ->
        case label(output["selected"], frozen.packet["candidates"]) do
          {:ok, _} -> []
          _ -> ["candidate_meaning_or_span_reference"]
        end
    end
  end

  @doc "Contract-aware structural diagnostics; no generated text and no semantic verdict."
  def diagnostics(output, frozen, inventory, now, "evidence-selection-v22") do
    items = frozen.packet["candidates"]

    cond do
      EvidencePacket.verify(frozen, inventory, now) != :ok ->
        ["packet_stale"]

      not is_map(output) ->
        ["output_shape"]

      Enum.sort(Map.keys(output)) != Enum.sort(Enum.map(items, & &1["candidate_id"])) ->
        ["candidate_coverage"]

      true ->
        Enum.with_index(items, 1)
        |> Enum.flat_map(fn {item, i} ->
          row = output[item["candidate_id"]]

          cond do
            not is_map(row) or Enum.sort(Map.keys(row)) != ~w(meaning_id verdict) ->
              ["assessment_shape_#{i}"]

            row["meaning_id"] not in item["meaning_ids"] ->
              ["meaning_mismatch_#{i}"]

            not Map.has_key?(@ratings, row["verdict"]) ->
              ["invalid_verdict_#{i}"]

            true ->
              []
          end
        end)
    end
  end

  def diagnostics(output, frozen, inventory, now, "evidence-selection-v21") do
    cond do
      not is_map(output) ->
        ["output_shape"]

      output["decision"] not in ["select", "abstain"] ->
        ["invalid_decision"]

      not is_list(output["selected"]) ->
        ["selected_not_array"]

      Map.has_key?(output, "news_review") ->
        ["unexpected_news_review"]

      output["decision"] == "select" and Map.has_key?(output, "abstention_reason") ->
        ["unexpected_abstention_reason"]

      output["decision"] == "abstain" ->
        code = output["abstention_reason"]

        cond do
          output["selected"] != [] ->
            ["abstention_has_selections"]

          not Map.has_key?(output, "abstention_reason") ->
            ["missing_abstention_reason"]

          not is_binary(code) ->
            ["abstention_reason_type"]

          String.trim(code) == "" ->
            ["blank_abstention_reason"]

          code not in @abstention_codes ->
            ["unknown_abstention_code"]

          code == "no_candidates" != (frozen.packet["candidates"] == []) ->
            ["abstention_packet_mismatch"]

          true ->
            diagnostics(
              Map.delete(output, "abstention_reason"),
              frozen,
              inventory,
              now,
              "evidence-selection-v17"
            )
        end

      true ->
        diagnostics(output, frozen, inventory, now, "evidence-selection-v17")
    end
  end

  def diagnostics(output, frozen, inventory, now, "evidence-selection-v20") do
    if is_map(output) do
      required = note_fields(frozen.packet).(output["decision"])
      notes = Map.take(output, ~w(abstention_reason news_review))
      errors = for key <- required, not valid_note?(notes[key]), do: "invalid_" <> key

      cond do
        errors != [] ->
          errors

        map_size(notes) != length(required) ->
          ["unexpected_note"]

        true ->
          diagnostics(
            Map.drop(output, required),
            frozen,
            inventory,
            now,
            "evidence-selection-v17"
          )
      end
    else
      ["output_shape"]
    end
  end

  def diagnostics(output, frozen, inventory, now, "evidence-selection-v19") do
    case diagnostics(output, frozen, inventory, now, "evidence-selection-v17") do
      [] -> FactCoverage.citation_checks(output["selected"], frozen)
      codes -> codes
    end
  end

  def diagnostics(output, frozen, inventory, now, "evidence-selection-v18") do
    case diagnostics(
           FactCoverage.projected(output),
           frozen,
           inventory,
           now,
           "evidence-selection-v17"
         ) do
      [] -> FactCoverage.diagnostics(output, frozen)
      codes -> codes
    end
  end

  def diagnostics(output, frozen, inventory, now, v) when v in ~w(pilot-v5 pilot-v7 pilot-v8) do
    case DevilsDictionary.Curation.RankedBallot.inspect_ranking(output, frozen, v) do
      {:ok, decoded} -> diagnostics(decoded, frozen, inventory, now, :expanded_v3)
      {:error, codes} -> codes
    end
  end

  def diagnostics(output, frozen, inventory, now, version)
      when version in ~w(pilot-v2 pilot-v3 pilot-v4) do
    case DevilsDictionary.Curation.CompactBallot.expand(output, frozen) do
      {:ok, decoded} -> diagnostics(decoded, frozen, inventory, now, expanded_contract(version))
      _ -> ["invalid_compact_ballot"]
    end
  end

  def diagnostics(output, frozen, inventory, now, version)
      when version in ["pilot-v1", :expanded_v3] do
    case diagnostics(output, frozen, inventory, now) do
      [] ->
        rows = output["selected"]

        cond do
          length(rows) > 6 ->
            ["selection_limit"]

          not unique_candidates?(rows) ->
            ["duplicate_candidate"]

          not codepoint_lengths?(rows) ->
            ["reason_codepoint_limit"]

          version == "pilot-v1" and not Enum.all?(rows, &complete_reason?(&1["reason"])) ->
            ["reason_incomplete"]

          not quotes_supported?(rows, frozen) ->
            ["uncited_quotation"]

          true ->
            []
        end

      codes ->
        codes
    end
  end

  def diagnostics(output, frozen, inventory, now, "evidence-selection-v17") do
    case diagnostics(output, frozen, inventory, now, "evidence-selection-v16") do
      [] -> if quotes_supported?(output["selected"], frozen), do: [], else: ["uncited_quotation"]
      codes -> codes
    end
  end

  def diagnostics(output, frozen, inventory, now, version)
      when version in ~w(evidence-selection-v15 evidence-selection-v16) do
    case diagnostics(output, frozen, inventory, now, "evidence-selection-v14") do
      [] ->
        cond do
          not unique_candidates?(output["selected"]) -> ["duplicate_candidate"]
          not codepoint_lengths?(output["selected"]) -> ["reason_codepoint_limit"]
          true -> []
        end

      codes ->
        codes
    end
  end

  def diagnostics(output, frozen, inventory, now, contract) do
    case diagnostics(output, frozen, inventory, now) do
      [] ->
        cond do
          contract in ~w(evidence-selection-v4 evidence-selection-v5 evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10 evidence-selection-v11 evidence-selection-v12 evidence-selection-v13 evidence-selection-v14) and
              length(output["selected"]) > 3 ->
            ["selection_limit"]

          contract in ~w(evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10 evidence-selection-v11 evidence-selection-v12 evidence-selection-v13 evidence-selection-v14) and
              not Enum.all?(output["selected"], &complete_reason?(&1["reason"])) ->
            ["reason_incomplete"]

          true ->
            []
        end

      codes ->
        codes
    end
  end

  defp note_fields(packet) do
    news =
      if Enum.any?(packet["candidates"], &(&1["kind"] == "news")), do: ["news_review"], else: []

    fn
      "abstain" -> ["abstention_reason" | news]
      _ -> news
    end
  end

  defp valid_note?(v) when is_binary(v),
    do:
      String.length(v) <= 200 and String.length(String.trim(v)) >= 16 and
        length(String.split(v)) >= 4 and
        complete_reason?(v)

  defp valid_note?(_), do: false

  def validate_contract(output, frozen, inventory, now, v)
      when v in ~w(pilot-v5 pilot-v7 pilot-v8) do
    with {:ok, decoded} <- DevilsDictionary.Curation.RankedBallot.expand(output, frozen, v) do
      validate_contract(decoded, frozen, inventory, now, :expanded_v3)
    end
  end

  def validate_contract(output, frozen, inventory, now, version)
      when version in ~w(pilot-v2 pilot-v3 pilot-v4) do
    with {:ok, decoded} <- DevilsDictionary.Curation.CompactBallot.expand(output, frozen) do
      validate_contract(decoded, frozen, inventory, now, expanded_contract(version))
    end
  end

  def validate_contract(output, frozen, inventory, now, version)
      when version in ["pilot-v1", :expanded_v3] do
    with {:ok, rows} <- validate(output, frozen, inventory, now),
         true <- length(rows) <= 6 and unique_candidates?(rows) and codepoint_lengths?(rows),
         true <-
           Enum.all?(
             rows,
             &(&1["candidate_id"] != inventory.target["fixed_lead_id"] and
                 (version == :expanded_v3 or complete_reason?(&1["reason"])))
           ),
         true <- quotes_supported?(rows, frozen) do
      {:ok, rows}
    else
      {:error, :packet_stale} = error -> error
      _ -> {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, "evidence-selection-v22" = contract) do
    if diagnostics(output, frozen, inventory, now, contract) == [] do
      rows =
        for c <- frozen.packet["candidates"],
            r = output[c["candidate_id"]],
            elem(rating(r["verdict"]), 0) == :yes do
          %{
            "candidate_id" => c["candidate_id"],
            "meaning_id" => r["meaning_id"],
            "evidence_ids" => Enum.map(c["spans"], & &1["evidence_id"]),
            "reason" => r["verdict"],
            "relation" => "literal"
          }
        end

      validate(
        %{"selected" => rows, "decision" => if(rows == [], do: "abstain", else: "select")},
        frozen,
        inventory,
        now
      )
    else
      {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, version)
      when version in ~w(evidence-selection-v20 evidence-selection-v21) do
    case diagnostics(output, frozen, inventory, now, version) do
      [] ->
        validate_contract(
          Map.drop(output, ~w(abstention_reason news_review)),
          frozen,
          inventory,
          now,
          "evidence-selection-v17"
        )

      _ ->
        {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, "evidence-selection-v19") do
    with {:ok, rows} <-
           validate_contract(output, frozen, inventory, now, "evidence-selection-v17"),
         [] <- FactCoverage.citation_checks(rows, frozen) do
      {:ok, rows}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, "evidence-selection-v18") do
    with {:ok, rows} <-
           validate_contract(
             FactCoverage.projected(output),
             frozen,
             inventory,
             now,
             "evidence-selection-v17"
           ),
         [] <- FactCoverage.diagnostics(output, frozen) do
      {:ok, rows}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, "evidence-selection-v17") do
    with {:ok, rows} <-
           validate_contract(output, frozen, inventory, now, "evidence-selection-v16"),
         true <- quotes_supported?(rows, frozen) do
      {:ok, rows}
    else
      false -> {:error, :invalid_selection}
      error -> error
    end
  end

  def validate_contract(output, frozen, inventory, now, version)
      when version in ~w(evidence-selection-v15 evidence-selection-v16) do
    with {:ok, labelled} <-
           validate_contract(output, frozen, inventory, now, "evidence-selection-v14"),
         true <- unique_candidates?(labelled),
         true <- codepoint_lengths?(labelled) do
      {:ok, labelled}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, contract)
      when contract in ~w(evidence-selection-v6 evidence-selection-v7 evidence-selection-v8 evidence-selection-v9 evidence-selection-v10 evidence-selection-v11 evidence-selection-v12 evidence-selection-v13 evidence-selection-v14) do
    with {:ok, labelled} <-
           validate_contract(output, frozen, inventory, now, "evidence-selection-v5"),
         true <- Enum.all?(labelled, &complete_reason?(&1["reason"])) do
      {:ok, labelled}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_selection}
    end
  end

  def validate_contract(output, frozen, inventory, now, contract)
      when contract in ~w(evidence-selection-v4 evidence-selection-v5) do
    if is_map(output) and is_list(output["selected"]) and length(output["selected"]) <= 3,
      do: validate(output, frozen, inventory, now),
      else: {:error, :invalid_selection}
  end

  def validate_contract(output, frozen, inventory, now, contract)
      when contract in ~w(evidence-selection-v1 evidence-selection-v2 evidence-selection-v3),
      do: validate(output, frozen, inventory, now)

  def validate_contract(_, _, _, _, _), do: {:error, :unsupported_output_contract}

  # This is a conservative completeness check, not a semantic grounding verifier.
  # Exact text only. A matching quotation does not establish correct speaker,
  # interpretation or context. Never join separate spans to make a quotation.
  @quotes ~r/"([^"]+)"|“([^”]+)”|«([^»]+)»|‘(.+?)’(?![\p{L}\p{N}])|(?<![\p{L}\p{N}])'(.+?)'(?![\p{L}\p{N}])/us
  defp quotes_supported?(rows, frozen) do
    candidates = Map.new(frozen.packet["candidates"], &{&1["candidate_id"], &1["spans"]})

    Enum.all?(rows, fn row ->
      spans =
        Enum.filter(
          Map.fetch!(candidates, row["candidate_id"]),
          &(&1["evidence_id"] in row["evidence_ids"])
        )

      Regex.scan(@quotes, row["reason"], capture: :all_but_first)
      |> Enum.all?(fn groups ->
        quote = Enum.find(groups, &(&1 != ""))

        Enum.any?(spans, fn span ->
          is_binary(span["text"]) and String.contains?(span["text"], quote)
        end)
      end)
    end)
  end

  defp unique_candidates?(rows),
    do: length(Enum.uniq_by(rows, & &1["candidate_id"])) == length(rows)

  defp codepoint_lengths?(rows),
    do: Enum.all?(rows, &(length(String.codepoints(&1["reason"])) in 1..200))

  def expanded_contract("pilot-v2"), do: "pilot-v1"
  def expanded_contract(version) when version in ~w(pilot-v3 pilot-v4), do: :expanded_v3
  def expanded_contract(version), do: version

  def punctuation_flags(version, reason)
      when version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v7 pilot-v8),
      do: if(complete_reason?(reason), do: [], else: ["missing_terminal_punctuation"])

  def punctuation_flags(_, _), do: []

  defp complete_reason?(reason) do
    Regex.match?(~r/[.!?]["”’']?$/u, String.trim(reason))
  end

  def validate(output, frozen, inventory, now) do
    with :ok <- EvidencePacket.verify(frozen, inventory, now),
         true <- shape?(output),
         true <- output["decision"] == "abstain" == (output["selected"] == []),
         selected = output["selected"],
         true <-
           length(Enum.uniq_by(selected, &{&1["candidate_id"], &1["meaning_id"]})) ==
             length(selected),
         {:ok, labelled} <- label(selected, frozen.packet["candidates"]) do
      {:ok, labelled}
    else
      {:error, :packet_stale} = stale -> stale
      _ -> {:error, :invalid_selection}
    end
  end

  defp shape?(%{"decision" => decision, "selected" => rows} = output) when is_list(rows) do
    Map.keys(output) |> Enum.sort() == ~w(decision selected) and decision in ["select", "abstain"] and
      length(rows) <= 24 and Enum.all?(rows, &choice?/1)
  end

  defp shape?(_), do: false

  defp choice?(
         %{
           "candidate_id" => c,
           "meaning_id" => m,
           "evidence_ids" => ids,
           "relation" => relation,
           "reason" => reason
         } = row
       ) do
    Enum.sort(Map.keys(row)) == ~w(candidate_id evidence_ids meaning_id reason relation) and
      is_binary(c) and is_binary(m) and is_list(ids) and ids != [] and
      Enum.all?(ids, &is_binary/1) and length(Enum.uniq(ids)) == length(ids) and
      relation in ~w(literal reported_event editorial_analogy) and is_binary(reason) and
      String.length(String.trim(reason)) in 1..200
  end

  defp choice?(_), do: false

  defp label(selected, candidates) do
    candidates = Map.new(candidates, &{&1["candidate_id"], &1})

    Enum.reduce_while(selected, {:ok, []}, fn choice, {:ok, acc} ->
      candidate = candidates[choice["candidate_id"]]
      ids = if candidate, do: Enum.map(candidate["spans"], & &1["evidence_id"]), else: []

      relation_ok =
        candidate && (choice["relation"] != "reported_event" or candidate["kind"] == "news")

      if relation_ok && choice["meaning_id"] in candidate["meaning_ids"] &&
           Enum.all?(choice["evidence_ids"], &(&1 in ids)) do
        item =
          Map.merge(choice, %{
            "attribution" => candidate["attribution"],
            "source_url" => candidate["source_url"],
            "assertion_type" =>
              if(choice["relation"] == "editorial_analogy",
                do: "labelled_editorial_interpretation",
                else: "attributed_source_evidence"
              )
          })

        {:cont, {:ok, acc ++ [item]}}
      else
        {:halt, {:error, :invalid_selection}}
      end
    end)
  end
end
