defmodule DevilsDictionary.Curation.EvidenceSelection do
  @moduledoc """
  Structural evidence-selection contract for later ballots. It labels an
  interpretation, never writes a factual claim and is not a semantic verifier.
  """
  alias DevilsDictionary.Curation.Runtime.EvidencePacket
  alias DevilsDictionary.Curation.FactCoverage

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
  def completion_diagnostics(response, contract)
      when contract in ~w(evidence-selection-v14 evidence-selection-v15 evidence-selection-v16 evidence-selection-v17 evidence-selection-v18 evidence-selection-v19) do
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
