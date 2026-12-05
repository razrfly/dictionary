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
Pass: nominate a broader development check against the unchanged ten-case repair gates, not qualification completion or promotion. Failure: retain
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

## Per-refusal diagnosis and offline evidence

All four used immutable original model configuration **4** in the isolated comparison authority, hash `569fb4a6ff0cd8c447946899932d80838f174c7a79e2bd89eb3f27d032852a28`, `evidence-selection-v12` (v11 guidance/schema v10). Numeric IDs are authority-local; the hash identifies the immutable configuration.

The exact failing rule in `EvidenceSelection.label/2` is `choice["relation"] != "reported_event" or candidate["kind"] == "news"`. The recorded generic code `candidate_meaning_or_span_reference` conflates relation-kind compatibility with ID failures; IDs were independently checked here.

| Case ID | Offending candidate / kind / relation | Tokens; stop | Intended application contract |
|---|---|---|---|
| `p4guide-accusation:page-1:1` | `development:accusation:passage` / quotation / reported_event | 457; stop | FAIL |
| `p4guide-poverty:page-1:1` | `development:poverty:passage` / quotation / reported_event | 321; stop | FAIL |
| `p4guide-earthquake:page-1:1` | `development:earthquake:passage` / quotation / reported_event | 291; stop | FAIL |
| `p4guide-deception:page-1:1` | `development:deception:passage` / quotation / reported_event | 331; stop | FAIL |

Each response satisfies its offered JSON schema and has valid candidate/meaning/span IDs, complete punctuation and length <=200; each independently fails the stricter application contract. Packet hashes, exact old generated schema and eligibility at execution/current time verified. There is no stale evidence, malformed JSON, output-token exhaustion, transport retry or new timeout in these four. Their causes converge only after checking each observation, not by assuming a shared code means a shared cause.

### accusation — original offending choice

```json
{
  "candidate_id": "development:accusation:passage",
  "evidence_ids": [
    "8b729e34549aa4dcc3a725620ad60c16450df929734a635a7d9c1083eb934768",
    "8409e75ee406414375bb87c554011cfeb6604f776c42825500670c838d58d27c"
  ],
  "meaning_id": "wordnet:oewn-06743529-n",
  "reason": "Nixon's 1973 statement documents specific accusations regarding Watergate involvement and denies prior knowledge or participation.",
  "relation": "reported_event"
}
```

Original v12 validation: **refused**. New v13 validation of the **unchanged** output: **refused**. New generation schema excludes its quotation-only `reported_event` choice. A separate offline counterfactual object changing only relation to `literal` passes both validators, isolating that rule; no original bytes/reasons/grade are modified and **zero model successes are added**.

### poverty — original offending choice

```json
{
  "candidate_id": "development:poverty:passage",
  "evidence_ids": [
    "8da8fe729abc0efe91abc607c3b9b8f5abb904a149cf5ff485bf8416d43b3764",
    "07e2c620e244992faef78136673c8d78d570ecca534eee7c9e36087e0653e594"
  ],
  "meaning_id": "wordnet:oewn-14516729-n",
  "reason": "This 1964 presidential speech documents a declared war on poverty, illustrating the term's application to a specific historical case.",
  "relation": "reported_event"
}
```

Original v12 validation: **refused**. New v13 validation of the **unchanged** output: **refused**. New generation schema excludes its quotation-only `reported_event` choice. A separate offline counterfactual object changing only relation to `literal` passes both validators, isolating that rule; no original bytes/reasons/grade are modified and **zero model successes are added**.

### earthquake — original offending choice

```json
{
  "candidate_id": "development:earthquake:passage",
  "evidence_ids": [
    "a1f44dcd8fbf6595858e28e8b80d4b91fc6e78cb7c53e291f740786a9c42da26"
  ],
  "meaning_id": "wordnet:oewn-07443554-n",
  "reason": "This USGS retrospective summary attributes an estimate of over 3000 deaths to Gladys Hansen and Emmet Condon, illustrating the catastrophic impact of a documented earthquake case.",
  "relation": "reported_event"
}
```

Original v12 validation: **refused**. New v13 validation of the **unchanged** output: **refused**. New generation schema excludes its quotation-only `reported_event` choice. A separate offline counterfactual object changing only relation to `literal` passes both validators, isolating that rule; no original bytes/reasons/grade are modified and **zero model successes are added**.

### deception — original offending choice

```json
{
  "candidate_id": "development:deception:passage",
  "evidence_ids": [
    "fac401a59e4f9d7ef7e7aa07b9f60160e49ab19e71e7386942990187890c03a5",
    "eaf4e9feb9a98c66a2c8cb03c043f73a394f8f55a0e587a959ad74f14f35be67"
  ],
  "meaning_id": "wordnet:oewn-06770936-n",
  "reason": "This 1962 presidential address documents a specific dispute where the speaker labels Soviet assurances as false, testing the term against a historical case.",
  "relation": "reported_event"
}
```

Original v12 validation: **refused**. New v13 validation of the **unchanged** output: **refused**. New generation schema excludes its quotation-only `reported_event` choice. A separate offline counterfactual object changing only relation to `literal` passes both validators, isolating that rule; no original bytes/reasons/grade are modified and **zero model successes are added**.


The four reasons themselves preserve the source frame: Nixon’s own statement and denial; a declared Johnson campaign rather than its success; USGS’s attributed estimate; Kennedy’s address labelling an assurance false. This is AI-assisted semantic assessment, separate from their whole-output refusal. No general model incapability follows. Remaining uncertainty: hidden reasoning and original HTTP wire bytes are not retained; current proof uses complete logical request envelopes, first decoded responses and completion metadata.

## Audit conclusions

All **10** previously unsupported/insufficient reasons (3 unsupported, 7 insufficient) are paired with exact cited passages in [the source-versus-claim audit](phase4-kind-aware-source-audit-v1.md) and [machine-readable audit](evidence/phase4-kind-aware-audit-v1.json). Source payloads in all 20 exact frozen requests match their full packets. War’s relevant fictional passages and hope’s modal gloss were present, not trimmed; some contrasts use evidence elsewhere in the packet but not their cited spans. Sparse definitions intentionally lack particular cases. There is no demonstrated source retrieval defect to repair here.

Six A incompleteness refusals sit at exactly 200 characters. They include two source-supported but unpunctuated thoughts and four insufficient reasons; an A hope reason at exactly 200 is complete. A bound/completion interaction is plausible but causal attribution to decoder versus model planning remains untested. B’s four relation refusals and its shorter war/hope errors are not caused by reaching 200. No length, punctuation, inference or qualification limit was relaxed.

No deterministic rubric contradiction was found. The audit explicitly retains borderline framing judgments (A war’s “documented” inside labelled satire; qualitative stability versus “approximately constant” in a dictionary example). A hope’s contrast is internal to its cited poem; B hope’s comparison imports an uncited lexical gloss. These are executor AI-assisted judgments, not independent review or human calibration. Initial sealed ratings and historical grades remain unchanged.

Implemented: schema generation/validator compatibility only. Untested: future v13 generation behavior, whether 4B produces better source-faithful useful selections, and the mechanism behind reason-bound incompleteness. No hardcoded answers, handwritten replacement reasons, output stripping, holdout tuning or repeated inference.

Offline model checks verify every installed manifest/layer hash and size, GGUF qwen35/Q4_K_M metadata and native template hash. Both prospective configurations fit native complete-request checks: war 6,966, accusation 3,911, solitude 1,997 input tokens, each plus 1,024 reserved output within 8,192. These are prospective measurements, not live model results or registered/qualified bindings. Full evidence: [offline checks](evidence/phase4-kind-aware-proposal-offline-checks-v1.json), [original response replay](evidence/phase4-kind-aware-replay-v1.json).

## Exact-head verification and stop

Implementation `51f8fc59737aef94fab37ae7a1b1ffc35f7fa566` passed
`mix precommit --max-cases 8 --seed 451579`: **3,524 tests + 19 doctests,
zero failures**, 567.3 seconds. Sixteen focused tests passed. Exact-head offline
replay independently verifies all four original refusals; causal-isolation
fixtures do not add a model observation. All 27 constraint observations, ten
problematic claims, exact source span hashes and public redaction were checked.
Executor review covered v13 schema generation, unchanged validation/guidance,
whitelist compatibility and the offline script; no independent code review or
human calibration is claimed. Results-only additions change documentation/data.

**Zero new inference calls or charges.** No model configurations were registered,
no services/workloads started/stopped, no edits to the serving checkout, no
migration/deployment/merge/editor activation. Prior DEVELOPMENT FAIL and all
frozen grades remain unchanged. The six-call protocol is only a proposal; actual
runtime metadata, immutable configuration IDs/hashes, quiet admission, daily
budget, all input freezes and the blinding nonce must be reverified before a
later authorized execution. Qualification remains HOLD.
