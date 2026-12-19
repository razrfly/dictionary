# Offline structural replay only. Never print passages or reasons.
for f <- ~w(../phase5a/offline ../phase5a/panel pilot runner decision),
    do: Code.require_file(f <> ".ex", __DIR__)

alias DevilsDictionary.Curation.{Digest, EvidenceSelection, FactCoverage}
alias DevilsDictionary.PrivatePilot.Decision
:test = Mix.env()
"p336mock" = System.fetch_env!("MIX_TEST_PARTITION")

for dir <- ~w(persona-v16 source-v17 facts-v18 citations-v19) do
  files = Path.wildcard("../../private/phase4-#{dir}-dev/*-capture/*-source_exchange.json")

  results =
    for file <- files do
      d = Jason.decode!(File.read!(file))["data"]["data"]
      packet = Jason.decode!(List.last(d["request"]["messages"])["content"])
      {:ok, now, _} = DateTime.from_iso8601(packet["frozen_at"])
      frozen = %{packet: packet, hash: Digest.term(packet)}
      inv = %{items: packet["candidates"], target: packet["target"], meanings: packet["meanings"]}

      with {:ok, raw} <- Jason.decode(d["captured"]["response"]["message"]["content"] || "") do
        output = FactCoverage.projected(raw)

        versions =
          for v <- 15..19 do
            original = if v == 18 and dir == "facts-v18", do: raw, else: output

            if v == 18 and dir != "facts-v18",
              do: :na,
              else:
                elem(
                  EvidenceSelection.validate_contract(
                    original,
                    frozen,
                    inv,
                    now,
                    "evidence-selection-v#{v}"
                  ),
                  0
                )
          end

        case Decision.validate(output, frozen, inv, now) do
          {:ok, rows} ->
            {versions,
             if(
               (dir == "facts-v18" and FactCoverage.diagnostics(raw, frozen) != []) or
                 Enum.any?(rows, &(&1["flags"] != [])),
               do: :flagged,
               else: :valid
             )}

          {:error, why} ->
            {versions, why}
        end
      else
        _ -> :invalid_json
      end
    end

  IO.inspect({dir, length(files), Enum.frequencies(results)})
end
