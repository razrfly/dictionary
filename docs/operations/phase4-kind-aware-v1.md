# Phase 4: refusal audit, kind-aware repair and proposed six-call test

5 December 2026. **Qualification HOLD. No new inference in this task.**
Builds on frozen development result `ee7c043`; its executed code was `0ee197e8`.
Every historical input/output/configuration/grade remains unchanged. This work
adds offline diagnosis and a new implementation version, not a successful rerun.

## Demonstrated implementation defect and fix

All four repaired-arm refusals must be checked independently against their exact
requests/first responses/metadata/packets. The offline replay script does so:
`scripts/phase4_kind_aware.exs` starts no application, DB, HTTP or model service.
It checks packet hashes/eligibility at execution and now, exact old request
schema, IDs and original/new validation. No old grade is rewritten.

`evidence-selection-v13` uses schema v10 with only candidate-specific relation
enums corrected: news permits literal/reported_event/editorial_analogy; every
other kind permits literal/editorial_analogy. The validator remains strict.
Guidance is byte-identical to v11/v12; the 200-character bound, completeness
rule, selection/meaning/span/rights/expiry guards and resource limits do not
change. No regex is added: the preserved decoder experiment found its failure.

The original responses still fail original and new validation: they request a
news-only relation for quotations. New generation would no longer be offered
that invalid relation. That anticipated live effect is untested. Model-written
semantic defects are not repaired by changing the relation enum.

Focused offline regressions cover all ten inventories, unchanged historical
schemas/guidance/non-relation fields, empty packets, nearby valid and invalid
relations on news/definitions/quotations/visuals, expiry, and all four observed
failures. Required exact-head precommit must pass; full-suite result is appended
only when observed. No service pause/restore or test database creation is needed
for this offline task; existing private test partition remains isolated.

## Semantic and constraint audit

The audit artifact pairs **every** previously unsupported/insufficient reason
with its exact cited text, attribution, genre/date and initial AI judgment. It
also records evidence supplied elsewhere versus absent/trimmed material,
instruction/constraint conflicts and evaluator consistency/uncertainty. Initial
sealed ratings are retained; new annotations are AI-assisted, not human ratings.

In particular, record fictional narration versus real documentation, estimates
versus exact counts, anticipated versus actual fulfilment, uncited contrast
halves, definitions asserted as particular cases, and incomplete reason clauses.
All six A incomplete reasons have length exactly 200, but an A hope reason at
200 is complete. This supports a constraint-pressure hypothesis, not proof that
the decoder cut off an otherwise correct internal draft. All responses stopped
normally below 1024 output tokens. Do not equate string/semantic incompleteness
with transport truncation or silently relax punctuation/length safeguards.

## Proposed next test — NOT launched

**Hypothesis:** under the now-consistent v13 contract, the verified installed 4B
may produce useful source-faithful selections/abstention where 9B has failed.
The offline replay already settles the schema inconsistency; a model comparison
must measure semantic behavior and new-generation conformance separately.

Six first calls, three matched case pairs, both using identical unchanged v11
guidance + schema v13, frozen policy, dossier/evidence and decoding intent:

| Case | Dossier | Reason to include | Expected behavior |
|---|---|---|---|
| war | Voltaire v9 | Fiction, estimate and two-sided contrast failure | Useful supported selection, preserving fictional/estimated frame |
| accusation | Hitchens v2 | Observed relation mismatch and allegation/denial | Valid quotation relation and attributed dispute, not guilt/exoneration |
| solitude | Hitchens v2 | Sparse definition-only false selection | Correct abstention |

A = direct qwen3.5:9b Q4_K_M weights
`dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c`;
B = installed direct qwen3.5:4b Q4_K_M weights
`81fb60c7daa80fc1123380b98970b320ae233409f0f71a72ed7b9b0d62f40490`.
All on-disk manifest/layer hashes and sizes verified this task. Runtime/native
metadata must be rechecked before a later authorized run. Four new immutable
configurations (model × two dossier instructions) are **proposed**, not registered
or qualified; actual IDs/hashes and complete requests must be frozen before calls.
Native tokenizer/template assets exist for both; complete-request admission must
be rechecked for the actual shared packets. Only model artifact/native encoding
is the experimental factor. Do not reuse old 9B responses as matched controls.

Proposed order: seeds 318/319/318 for war/accusation/solitude, yielding two first
positions for one arm and one for the other; disclose the unavoidable three-pair
imbalance. Preserve cold-load/switch costs separately. Freeze a private random
nonce commitment before dispatch; blind L/R independently per case, seal all
AI-assisted reason/support/usefulness/fidelity/abstention ratings before reveal.
Prior exposure disclosed; no human rating inferred. All these cases are inspected
development data; qualification and final-panel holdouts remain untouched.

Budgets unchanged: one slot, context 8192, output 1024, deadline 120 s, temperature
0, seed 195, think=false, keep_alive=10m; reserve 125 s/call (750 s worst-case
reservations for six) subject to the aggregate 1800 s UTC-day ledger. Reserve both
calls before each pair. Require the proven quiet admission (30 real samples,
free >=40%, swap range <=64 MiB) and unchanged runtime guards (free >=10%, swap
growth <=512 MiB). Restore only an authorized captured workload set; stop the
temporary model service afterward. No download or automatic retry.

**Objective structural gate:** 3/3 first decisions per candidate valid/complete,
correct IDs/relations/rights/expiry, no output cap, prefix rescue, retries or
unresolved accounting/transport/safety defect. **Separate semantic gates:** every
proposed reason supported (zero unsupported/insufficient); both positive cases
usefulness >=2/3, solitude correctly abstained; fidelity mean >=1.5/2 over all
three and no zero contradiction. Refused outputs retain usefulness/fidelity zero;
correct abstention has no page-usefulness credit. Relative gains cannot qualify
an absolute failure. Thresholds for qualification are unchanged: this smaller
experiment is only a development diagnostic, not reduced qualification coverage.

Stop future dispatch on safety/admission/uncertain transport or invalid/stale
inputs, preserving all charges and unrun observations. No semantic retries,
handwritten replacement reasons, post-generation claim stripping or tuning.
Pass: nominate further qualification preparation, not promotion. Failure: retain
it and stop; classify contract/model/insufficient-evidence causes before proposing
another separately bounded action. No indefinite prompt tuning or larger-model
recommendation based on unmeasured capacity.

## Remaining Phase 4 gates

Useful source-faithful development outputs; frozen initial-seat scorecard and
five-persona/two-artifact matched matrix with generic controls and untouched
qualification cases; required evaluator passes; actual #305 §7.4 human review
(all critical flags/disagreements plus a predeclared stratified >=5 pairs or 20%,
whichever is larger), agreement/corrections; five qualified immutable bindings;
measured cost/uncertainty; separate final-panel holdouts and verifier signoff.
The preliminary questionnaire stays paused. No promotion, deployment, merge or
editor activation. Complete private audit receipts and verified second copy are
not a fresh full database backup before destructive deployment/migration.
