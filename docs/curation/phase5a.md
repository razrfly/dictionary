# Private nepotism preview · Phase 5A

## Phase 5A.3 · private provider snapshot

Use the external-drive PR checkout on the Mac Studio. Keep the dedicated
`p5fresh` partition separate from all test runs, the working installation and
Phase 4. The preview reads the existing private snapshot. Starting it does
not fetch remote content.

```sh
unset PHX_SERVER
export MIX_ENV=test MIX_TEST_PARTITION=p5fresh DD_NO_OBAN=1 DD_DATABASE_PORT=5434
mise exec -- mix run --no-start scripts/phase5a/preview.exs --fresh
```

Only the following separate command requests sources, and only for nepotism.
On a new private partition, use the same test environment above for the
initial create and migrate. Those steps are already complete on the Studio.

```sh
mise exec -- mix run --no-start scripts/phase5a/fetch.exs nepotism
```

The fetch process checks both database identities, uses manual Oban mode
and the existing admission, budget and retention rules. Its Guardian key
comes from the environment or the adjacent installation’s private .env
(`DD_ACCEPTANCE_INSTALLATION` can name that directory). Only the isolated
partition receives source records. No source body or credential belongs
in a PR, test fixture or log. The Studio run found a Guardian article and
one attributed Urban Dictionary entry. PoetryDB returned no match.
Commons requires a supported identity and declined this target.

The page joins just the matching English word, preserves both database
identities and pins all spans to the shared packet. Provider passages are
untrusted usage evidence. The scripts abstain on these new revisions.
A reload or reassessment never requests a provider. The preview rechecks
local permissions and expiry at access, at completion and every 30 seconds.
On changes it discards embedded passages, old ballots and editions, cancels
stale work and keeps the simulated charge. The next visit assesses the
remaining eligible packet. An open page requests a local reload at expiry.

The private preview runs the existing bounded redaction and cleanup on
startup and every minute. Keep it running through the last expiry. If
interrupted, restart promptly so cleanup resumes. There is no system
scheduler change. The installed database connection is read-only throughout.
Run `mise exec -- mix run --no-start scripts/phase5a/benchmark.exs --fresh`
with the same environment for a synthetic scorecard against the cache.

## Corpus-only alternative

For the unchanging dictionary-only case, run

```sh
MIX_ENV=test MIX_TEST_PARTITION=p5q DD_NO_OBAN=1 mise exec -- mix run --no-start scripts/phase5a/preview.exs --offline
```

Open http://127.0.0.1:4585/nepotism on the Studio. For a remote viewer,
forward that port over SSH with
`ssh -N -L 127.0.0.1:4585:127.0.0.1:4585 holden@holdens-mac-studio`.
Use the reachable Studio address if necessary. No login prompt is shown.
Anyone with local access can view and reassess. Keep the listener private.
Stop with Ctrl-C twice. Omitting `--offline` runs the original invented fixture
without starting a database connection.

## Installed evidence and synthetic voting

Offline mode opens one loopback database connection with read-only transactions.
The preview checks the installation identity and takes a repeatable-read snapshot
of public English dictionary candidates for nepotism. It uses the installed
Bierce, Johnson, WordNet and Wiktionary revisions, including attributed quotations
and typed examples. It needs no retrieval ledger or migration. No background
jobs, provider requests, inference, editor, public routes or publication start.
Source links are optional outbound references. The page loads no external assets.
External shelves and crowd records are outside this corpus-only inventory.

The priority Bierce entry leads without a vote. Each of the other eligible
records carries its source, revision, meaning, span locator and hashes.
Display-only evidence stays out of ballots. The five scripts key their reasons
to exact span digests. New spans receive abstentions. These scripted opinions
do not represent historical authors or actual model judgments.
The same packet goes to all seats. It is checked against the installed corpus
before serving a page and before accepting results. If the inventory changes,
the page fails closed. Restart to freeze a new packet. History stays in memory.

The initial Studio snapshot contains seven records. The Wiktionary definition
and usage example each receive four votes. The narrower Johnson gloss, WordNet
definition and retail quotation each receive three. All five abstain on a
reported accusation. A four-vote minimum and section limits apply. Failed
runs retain seat progress and never expose partial selections as a result.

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
terms within actual admission and daily limits. Only the explicit Phase 5A.3 fetch command has provider access. There is no inference adapter.

Call `DevilsDictionary.PrivatePanel.Benchmark.report(receipt, ratings)` on a
completed queue receipt. Ratings are optional maps keyed by persona name or
"Panel", e.g. `%{"Panel" => %{human_acceptance: 0, usefulness: 1}}`.
Record independent review of factual_support and usefulness as binary,
persona_fidelity as 0–2 and human_acceptance as binary. Missing is n=0.
Compare matched generic, individual and panel selections on the same packet
before drawing conclusions. Compare counts by model, dossier, case and version.
Seat latency measures script work. Panel time includes the final offline inventory check. Worker bytes are process snapshots.
No swap, model memory, operating cost or quality result can be inferred.
Live gates, durable scheduling, external provider controls, qualification
and publishing remain outside this proof. Phase 4 is HOLD.

Print the development manifest and a fresh synthetic report with
`MIX_ENV=test mix run --no-start scripts/phase5a/benchmark.exs`.
Add `--offline` immediately after the script name on the Studio for the installed case. An optional last argument is a private local JSON file of reviewer ratings
for this fixed case, for example `{"Panel":{"human_acceptance":0}}`.
No reviews are uploaded or saved. Confirm all unknown prior exposures
against historical runs before sampling.
