# Private panel proof · Phase 5A

From a checkout with the project's Elixir and dependencies installed, run

```sh
MIX_ENV=test mix run --no-start scripts/phase5a/preview.exs
```

Open http://127.0.0.1:4585/nepotism on the same machine. Sign in as
`staff` with the random password printed at startup. Keep that terminal private.
Stop with Ctrl-C twice. For an authorized remote checkout, forward the port
with `ssh -N -L 127.0.0.1:4585:127.0.0.1:4585 holdens-mac-studio` from the
viewing machine. Keep the exact host and port for origin checks.

This starts only an isolated Bandit listener and a single fixture queue.
No application startup, public route, database, editor, source fetch, model,
publication or persistent review record. Anyone with the session password
and local access can view and reassess. Do not proxy or expose the listener.
Restarting discards history, password and budget. Never supply real data.

## What to inspect

The first visit returns the permitted inventory while work is pending.
The page reloads once per second while pending. Look for the interview
example at 4/5, the rejected satire at 3/5 and the contrast at 2/5.
Open Provenance for the frozen case and the five scripted lenses.
A seat can explicitly abstain on a candidate. Broken or missing ballots
fail the run. Fixed glossary text is outside the vote. The examples and
reasons are invented. The dossier principles come from the Phase 3 catalog.

A reload reuses the assessment. Reassess deliberately spends another five
simulated call units and appends a receipt without replacing an identical
edition. Six attempts exhaust the 30-unit UTC-day allowance per process.
Failure reserves the full five units and permits a retry after 60 seconds.
The default provider is complete immediately. Tests inject outstanding
observations (30-second barrier, one late follow-up after 60 seconds),
worker loss, timeout, invalid receipts and exhausted budgets.

## Development only

`DevilsDictionary.PrivatePanel.pilot/0` records the ordered #318 sample.
Treat all 25 as exposed development terms. Never mix them into either holdout.
Only nepotism has a runnable case. After separate authorization, start with
one manual packet, record previous exposure and check rights, retention,
freshness and meaning before every use. Freeze the inventory and gaps.
Quarantine unsupported claims and lost attribution, uncertainty or genre.
Do not score living people. Review the first result before staging more
terms within actual admission and daily limits. No live adapter exists here.

Call `DevilsDictionary.PrivatePanel.Benchmark.report(receipt, ratings)` on a
completed queue receipt. Ratings are optional maps keyed by persona name or
"Panel", e.g. `%{"Panel" => %{human_acceptance: 0, usefulness: 1}}`.
Record independent review of factual_support and usefulness as binary,
persona_fidelity as 0–2 and human_acceptance as binary. Missing is n=0.
Compare matched generic, individual and panel selections on the same packet
before drawing conclusions. Compare counts by model, dossier, case and version.
Fixture latency measures script work. Worker bytes are process snapshots.
No swap, model memory, operating cost or quality result can be inferred.
Live gates, durable scheduling, external provider controls, qualification
and publishing remain outside this proof. Phase 4 is HOLD.

Print the development manifest and a fresh synthetic report with
`MIX_ENV=test mix run --no-start scripts/phase5a/benchmark.exs`.
An optional last argument is a private local JSON file of reviewer ratings
for this fixed case, for example `{"Panel":{"human_acceptance":0}}`.
No reviews are uploaded or saved. Confirm all unknown prior exposures
against historical runs before sampling.
