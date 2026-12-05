# Offline archive replay only. No application, database, HTTP or model service is started.
alias DevilsDictionary.Curation.{EvidenceSelection, Digest}
alias DevilsDictionary.Curation.Runtime.{RepairEvidence, EvidencePacket}
root = System.fetch_env!("DD_ARCHIVE_ROOT")
out = System.fetch_env!("DD_OFFLINE_OUTPUT")
read = fn file -> root |> Path.join(file <> ".json") |> File.read!() |> Jason.decode!() end

rows =
  for word <- ~w(accusation poverty earthquake deception) do
    report = read.(word <> "-report")
    result = report["cases"] |> hd() |> Map.fetch!("results") |> Enum.find(&(&1["arm"] == "B"))
    detail = result["result"]["detail"]
    request = read.(word <> "-requests") |> Enum.find(&(&1["arm"] == "B"))

    capture =
      read.(word <> "-first-final-messages") |> Enum.find(&(&1["blind_id"] == result["blind_id"]))

    raw = capture["data"]["unvalidated_final_message"]
    output = Jason.decode!(raw)
    archived = read.(word <> "-packets-and-token-checks") |> hd()
    frozen = %{packet: archived["packet"], hash: archived["hash"]}
    {:ok, inventory} = RepairEvidence.inventory(word)
    {:ok, at, _} = DateTime.from_iso8601(detail["finished_at"])
    :ok = EvidencePacket.verify(frozen, inventory, at)
    :ok = EvidencePacket.verify(frozen, inventory, DateTime.utc_now())
    true = EvidenceSelection.schema(frozen, "evidence-selection-v12") == request["body"]["format"]

    {:error, :invalid_selection} =
      EvidenceSelection.validate_contract(output, frozen, inventory, at, "evidence-selection-v12")

    {:error, :invalid_selection} =
      EvidenceSelection.validate_contract(output, frozen, inventory, at, "evidence-selection-v13")

    old_choices =
      hd(request["body"]["format"]["oneOf"])["properties"]["selected"]["items"]["oneOf"]

    new_choices =
      hd(EvidenceSelection.schema(frozen, "evidence-selection-v13")["oneOf"])["properties"][
        "selected"
      ]["items"]["oneOf"]

    offending =
      for choice <- output["selected"], choice["relation"] == "reported_event" do
        candidate =
          Enum.find(frozen.packet["candidates"], &(&1["candidate_id"] == choice["candidate_id"]))

        true = choice["meaning_id"] in candidate["meaning_ids"]

        true =
          Enum.all?(
            choice["evidence_ids"],
            &(&1 in Enum.map(candidate["spans"], fn s -> s["evidence_id"] end))
          )

        true = candidate["kind"] == "quotation"

        find = fn choices ->
          Enum.find(
            choices,
            &(hd(&1["properties"]["candidate_id"]["enum"]) == choice["candidate_id"])
          )["properties"]["relation"]["enum"]
        end

        true = "reported_event" in find.(old_choices)
        false = "reported_event" in find.(new_choices)

        %{
          choice: choice,
          kind: candidate["kind"],
          original_schema_relations: find.(old_choices),
          corrected_schema_relations: find.(new_choices),
          ids_valid: true
        }
      end

    true = length(offending) == 1

    %{
      case_id: detail["comparison_case"],
      word: word,
      configuration_id: detail["model_config_id"],
      configuration_hash: result["config_hash"],
      original_contract: "evidence-selection-v12",
      new_contract: "evidence-selection-v13",
      original_outcome: "refused",
      original_validator_replay: "invalid_selection",
      new_validator_replay: "invalid_selection",
      original_first_response: raw,
      first_response_sha256: Digest.sha256(raw),
      archived_prompt_sha256: detail["prompt_sha256"],
      request_wire_sha256: Digest.sha256(request["wire"]),
      source_hash_verified: true,
      source_current_and_at_execution: true,
      generation_stop: detail["metrics"]["generation_stop"],
      output_tokens: detail["metrics"]["eval_count"],
      transport_retries: detail["transport_retries"],
      offending: offending,
      verdict:
        "Schema permits a relation rejected by unchanged kind validator; not malformed JSON, token exhaustion, stale evidence or an execution timeout. Original output does not satisfy the intended kind-restricted application contract. Offline replay remains failed; no model success added."
    }
  end

File.write!(
  out,
  Jason.encode!(
    %{
      scope: "offline replay; zero inference; no changed historical grades",
      executed_code_sha: elem(System.cmd("git", ["rev-parse", "HEAD"]), 0) |> String.trim(),
      cases: rows
    }, pretty: true)
)

IO.puts(
  "Four original responses replayed offline: all retain refusal; all offending relations are excluded by v13; exact packet/schema/ID checks pass"
)
