# Private pilot-v1 decision rehearsal

This is an offline development exercise for #336. It does not replace V25, register a model, authorize a run or write an edition. The owner recorded bounded private approval in #336 on 19 December. Earlier packets cannot be treated as owner evaluations.

## Offline verification

Use the external Studio checkout with mise shims on PATH, PostgreSQL on port 5434 and a separate test partition. Never run tests in the receipt database.

```sh
export MIX_ENV=test MIX_TEST_PARTITION=p336mock DD_NO_OBAN=1 DD_DATABASE_PORT=5434 ERL_FLAGS="+S 6:6"
unset PHX_SERVER
mix run --no-start scripts/phase4b/replay336.exs
mix test test/scripts/private_decision_test.exs
mix precommit --max-cases 4
```

The replay uses archived request packets at their recorded freeze times for structural comparison. It cannot verify current rights or semantic accuracy. It emits aggregate verdicts only. The first directory contains eight v15 baseline responses and eight v16 candidate responses. The remaining sets contain eight v17, two v18 and two v19 responses. The five entries in each output tuple correspond to v15 through v19. Only the original v18 responses have the required facts field. Other versions use the projected selection schema. The final tuple element is the proposed outcome. Historical v18 diagnostics and v19 coverage checks remain review flags. Do not equate an accepted shape with a true claim.

## What the decision step establishes

The caller supplies five distinct named seats, a sealed packet, current inventory and the commit time. Eligibility is checked against the packet again. Each seat can abstain or submit one to six unique choices. Each choice uses the existing v17 reference and quotation checks. Generic-editor input is rejected. The fixed lead cannot receive votes.

Support is counted per candidate and meaning. Sort by descending support, frozen order and meaning ID. Keep one dictionary definition, two examples, two quotations and one each of news, visual and crowd usage, at most six overall. Match usage to the primary definition when present. Suppress duplicate spans and record overflow. Below three qualifying highlights the selected list is empty and the receipt remains inspectable.

News uses the existing dated and attributed eligibility check plus a conservative case-sensitive ordinary-use screen. Capitalized-only mentions may be false negatives. A lowercase mention does not establish topical relevance. Keep human review for unsupported interpretations, missing denials, attribution and relevance. This code cannot publish or grant seat qualification.

## Stage one · pilot-v2

The six failed pilot-v1 first responses are sealed. Separate authorization on 19 December permits one new comparison under private-336-nepotism-v2. Each C slot follows frozen packet order and cites all spans in that passage. M keys resolve only within that slot. Null means unselected and all nulls mean abstention. Each pick supplies a relation and a complete reason of at most 120 characters. The adapter expands references before applying the existing pilot-v1 checks and vote counting. No model or deadline changes.


## Stage one · pilot-v3

The owner separately authorized one new comparison under private-336-nepotism-v3. V2 stays sealed. Keep the compact prompt, schema, evidence checks and limits. Missing terminal punctuation adds a warning to each affected vote. Preserve the exact reason in memory without editing it. The journal stores the flag and hash.

Private approval covers one sequential first attempt per Granite seat and one matched generic control for nepotism. Each has a 45-second deadline plus a five-second reservation margin. The admission requires 330 seconds of available headroom. The fixed key and exclusive start file survive interruption. Never remove the claim or replay a failed attempt.

The provider cache is a separate migrated test partition p336fresh. The receipt journal is p4b1prep. Do not run tests in either. The operator runs news.exs for nepotism in the cache partition once, then prepare.exs --compact336-v3-check in the journal partition. This checks the current inventory, count and six bindings without dispatch. Only --compact336-v3-run starts the bounded window. The review listens on 127.0.0.1:4597/pilot/on/nepotism until expiry or 24 hours, whichever comes first. The review rechecks the packet, claims, costs and decisions on each request. Only flags and hashes of explanations survive the session. A changed inventory closes access. Owner W5 review is required before expansion. Phase 4 remains on HOLD.

## Receipt review after the live window

Run `MIX_ENV=test MIX_TEST_PARTITION=p4b1prep DD_NO_OBAN=1 DD_DATABASE_PORT=5434 mix run --no-start scripts/phase4b/browser.exs --v3` on the Studio. The loopback reader uses read-only connections and port 4598. It verifies the current inventory identity, six receipts and charges, evidence references, and both tallies. The page labels missing original prose explicitly and uses a separate view identity for ratings. Expired or changed evidence closes the view. This command never dispatches inference.

## Stage one · pilot-v4

Use the V3 evidence while eligible. Both arms compare candidates before voting and are asked to prefer one gloss and three or four useful choices when warranted. No enforced minimum or post-hoc deletion of votes. The five seats also apply their individual priorities. Keep the 4/5 threshold, compact schema, quote checks and punctuation warnings. Compare the number of all-item ballots, pairwise differences, distinct reasons and usefulness against the neutral editor.

In the private receipt environment above, browser.exs --v4-cache runs an independent time-limited memory process before dispatch. It opens a user-only local socket, accepts a single reason map per packet and seat, and expires at the earliest evidence deadline or 24 hours. Never restart this process to recover missing data. The journal stores hashes. The reader verifies each explanation against the journal after checking the eligible inventory and packet identity. Restart only the reader with browser.exs --v4 on port 4599. Losing the cache or changing the inventory closes access. The reader and cache cannot start inference. The exclusive --compact336-v4-run window is for one authorized comparison only.

## Stage one · pilot-v5

V5 uses the archived Qwen 3.5 9B configurations on all six requests. The operator starts browser.exs --v5-cache before the one authorized --compact336-v5-run and reads the verified journal with browser.exs --v5 on loopback port 4600. Keep prior versions sealed. No live retries.

Editors return an ordered shortlist of up to four distinct candidates and their reasons. Each reference maps to one meaning and every supplied span of its passage. An empty list means abstention. Support for the same sense comes first. Lower total rank breaks support ties and then packet order breaks equal sums. Four of five votes remain mandatory. The neutral control ranks independently.

Disputed passages remain in the private source record for human review but are excluded from the model input and valid reference set. The adapter assigns relations from the packet. For this nepotism experiment the brand metaphor is an analogy and Guardian polling coverage must be attributed as opinion or perception. The checks include a quarantine for names from the disputed example, dates, numeric tokens and unsupported misconduct language. These are narrow regression checks. They do not establish semantic truth or generalize to a new word without evaluation.

## Stage one · V6 diagnostic comparison

The V6 run uses the V5 contract and existing Qwen model configurations. Before dispatch require the V5 journal identity, ordered candidate IDs, model, configurations, dossiers and seat bindings to match. Recheck eligibility at the new freeze time. The new timestamp changes the packet hash. Keep the prior claim sealed. The independent V6 claim, local explanation cache and loopback reader use private-336-nepotism-v6, --v6-cache and --v6 on port 4601. A failure records the position and rule without storing refused prose. Do not retry.

## V7 · Application attribution

V7 checks the V6 inventory identity and candidate order before freezing. Use --v7-cache and --v7 for the private reader on port 4602 and --compact336-v7-check for preflight. The single approved --compact336-v7-run uses Qwen 3.5 9B on all six requests. The verified source record supplies the byline, outlet, date when available and usage label. A reason need not repeat them. Recheck the recorded relation and reason hash on display. The disputed passage remains outside the model input. The factual checks are regression guards and still need editorial review.

Owner review of nepotism is required before expansion. The owner has authorized progression after that review to five words and then fifteen only as the issue gates pass. No publication or Phase 4 promotion.
