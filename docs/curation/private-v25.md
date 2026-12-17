# Private V25 pilot

V25 is confined to the Studio development checkout and the 25 English pilot words. It never writes to the installed corpus or a public edition. The neutral control uses an inactive, proposed profile. It is not a voting member. The panel requires four of five. The control is scored separately using the same evidence and edition policy.

## Operations

Use the external Studio checkout at `/Volumes/LLM Models/dictionary/src/phase5-v25`. The cycle requires the project’s pinned Elixir toolchain on PATH. It locks the run, checks the cluster, selects the private partitions and disables background application jobs.

- `python3 scripts/phase4b/cycle25.py --scan` rechecks rights, source availability, dates and evidence. It queues changes without making inference or provider requests.
- `python3 scripts/phase4b/cycle25.py --run` requires all V24 panels settled. It completes only missing historical controls, checks the private provider cache, scans and drains the queue. An unchanged scan incurs no inference. Never run this concurrently with precommit or another qualification task.
- `STOP-V25` in the external dictionary private directory stops subsequent cycles and blocks subsequent matched calls. A stopped partial panel requires reconciliation. Never clear a claim to retry.
- `MIX_ENV=test MIX_TEST_PARTITION=p4b1prep DD_NO_OBAN=1 DD_DATABASE_PORT=5434 mix run --no-start scripts/phase4b/prepare.exs --compare WORD` returns the two anonymized selections only when the full identity and current evidence remain valid. Inspect privately. Do not copy raw output to reports. Do not run tests in this receipt database.
- Full verification uses `MIX_ENV=test MIX_TEST_PARTITION=p4b1mock DD_NO_OBAN=1 DD_DATABASE_PORT=5434 mix precommit --max-cases 4`.

The PostgreSQL queue survives process exit. The scheduled wakeup supplies the clock. A session lock excludes another drain. Jobs with no stored attempt, claim or start latch may recover after a crash. A claimed partial run stays blocked. Service latches and the inference ledger remain authoritative for budget reconciliation. Six calls reserve 750 seconds plus 30 seconds for service overhead. Insufficient headroom defers queued work to the next UTC day. Unassessed words take priority over changed words.

The semantic fingerprint includes ordered passages, attribution, source rights, publication dates, senses, profile/configuration bindings and the edition policy. Expired and withdrawn items leave the eligible inventory. Fresh checks of unchanged passages should not trigger inference. A new release of prompts, ranking or selection code must bump the policy version before a new cycle. Exact receipt identity is checked again for inspection. An observation-only change may withhold an old comparison pending review.

## Interpretation

The historical benchmark reuses the V24 first responses only when their original packet, configuration, bindings and inventory are reproducible. Rich V25 jobs use a fresh, shared six-arm cut and no reused ballots. The offline proof deliberately fabricates three positive votes plus a positive control to verify exclusion of the control from consensus. These results have no editorial value.

An exact headword mention in a news excerpt does not prove sense relevance. An attributed quotation demonstrates usage, not the truth of an allegation. Measure topical fit, reader value, correction of errors, omissions and over-selection independently. A completed queue is not release approval. Human comparison and held-out testing remain open.
