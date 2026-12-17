# 4B.1 · Private nepotism development pilot

Phase 4 qualification stays on HOLD. This workflow has no scheduled job,
editor, publication, service startup, source retrieval or web trigger.
The [private preview](phase5a.md) continues to use synthetic ballots.

## Offline preparation on the Studio

Use the external-drive checkout and the existing isolated preparation
database. Keep the ordinary test suite on a different partition.

```sh
cd "/Volumes/LLM Models/dictionary/src/phase5a-335"
unset PHX_SERVER
export MIX_ENV=test DD_NO_OBAN=1 DD_DATABASE_PORT=5434
MIX_TEST_PARTITION=p4b1prep mise exec -- mix run --no-start scripts/phase4b/prepare.exs --mock
```

Omit `--mock` to prepare only. Mock and scan modes never create a live plan receipt. See private-v25.md for matched runs.
The Studio preparation partition was created and migrated separately.
The script checks its cluster, requires synchronous commits, seeds proposed
profiles and inactive bot identities, and writes a private journal. It reads
the archived p4caplive configurations, installed corpus and p5fresh snapshot
through read-only connections. No operator credentials are needed in the
preview. The local contributor fixture has no password.

The provisional shared model is Granite 4.1 3B Q8_0 with the archived
evidence-selection-v14 contract. Five different instructions and immutable
bindings share model weights. Agreement can therefore be correlated.
The pilot provides development observations only.

The in-memory packet excludes the fixed lead and display-only rows. The
lead digest and eligible meaning labels are part of the frozen input.
The offline tokenizer measures each full request, including its response
schema and output allowance. Every serialized request hash must match.
The printed JSON file under the Studio private directory contains digests,
configuration references and token counts. It contains no passages.
Rebuild from the same authorized sources and frozen timestamp to reproduce
the packet. Changed evidence, permissions, expiry or bindings invalidate it.

## Mock checks and recovery

```sh
MIX_TEST_PARTITION=p4b1mock mise exec -- mix test test/scripts/private_pilot_test.exs
MIX_TEST_PARTITION=p4b1mock mise exec -- mix precommit --max-cases 4
```

The Studio rehearsal returns five deliberate abstentions. Repeating it on
unchanged inputs verifies the saved 17 events without another panel. The
test suite additionally exercises selections, false citations, partial
failures, budget changes and the real gateway with fake transport.

Inspect the durable journal in devils_dictionary_testp4b1prep on port 5434.

```sql
SELECT panel, event, recorded_at, data
FROM pilot_events
WHERE panel LIKE 'mock-verified-%' OR panel = 'private-nepotism-4b1-v24'
ORDER BY recorded_at;
```

Only a complete panel with all five validated receipts counts. A missing
selection is unselected, an empty ballot is an abstention, and neither
provides an invented objection. Four distinct supporters are required for
each candidate. Reasons are available in memory during review. The journal
retains hashes, evidence references, timings and decisions. The gateway's
inference ledger owns actual charges. Mock reservations are illustrative.

A started seat with no receipt requires inspection of the request key in
inference_attempts and the corresponding inference_ledger_entries. Keep the
claim in place, including after process death. Never replay a partial panel.
An uncertain attempt requires the existing gateway recovery procedure.

## Separate authorization checkpoint

There is no live command in the preparation script. Runner.authorized/4
requires an explicitly approved packet and request digest, UTC day, current
inventory reader, tokenizer context and a function returning current global
headroom in milliseconds. The operator must first reserve an exclusive
window outside the scheduled comparison, reconcile cross-partition usage
and overhead, verify runtime identity, memory plans and service authority,
and recheck source eligibility. The local gateway also enforces its budget.
Five 125-second reservations require 625 seconds before overhead.

The V24 viewer reads private-nepotism-4b1-v24. The original private-nepotism-4b1 remains the frozen baseline. Five sequential initial
responses are the ceiling. No transport retry, fallback, qualification
credit or automatic promotion is allowed.
