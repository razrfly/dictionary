# Source-faithfulness guidance-only comparison — 5 December 2026

Development only; qualification HOLD. No deployment, merge or editor activation.
Ten preserved source-faithful-v2 cases, unchanged inventories/dossiers, twenty
first calls. A: v10 guidance/schema. B: unchanged v11 guidance with unchanged
v10 schema, immutable evidence-selection-v12 identity. Only guidance changes.
All historical versions and responses remain unchanged.

Model: verified direct qwen3.5:9b Q4_K_M; generation 8192 context, 1024 output,
temperature 0, seed 195, think false, keep_alive 10m. Existing 120-second deadline,
one slot, 30-minute aggregate UTC-day budget and memory/swap guards stay fixed.
The operational private database uses normal DBConnection.ConnectionPool,
explicit test database/endpoint guards, real HTTP/system checks and no Oban.

Freeze all configuration hashes, dossiers, complete native requests/token checks,
source snapshots and pair order before inference. Use alternating case seeds
318/319, five first positions per arm; whole-pair budget requires two full
reservations. Halt future dispatch on safety/admission/uncertain transport or
invalid evidence. Preserve failed, incomplete and unrun observations; no semantic
retry, rewritten output or prefix rescue. Keep every admitted charge.

Expectations and rationale are evaluator-only in
priv/curation/evaluation/development/guidance-only-v1/expectations.json; never
model inputs. Eight useful cases: war, population, accusation, poverty, desire,
earthquake, deception, hope. Two abstentions: patience and solitude. The hope
expectation concerns the poem's internal comfort/no-demand contrast as labelled
interpretation; sincerity is not disqualified by the Voltaire dossier. It does
not support real psychological outcomes, literal birds or uncited contrasts.
Multiple eligible selections are allowed; no wording is prescribed.

B passes development only if ALL gates pass: ten valid completed outputs; every
proposal assessed with zero unsupported/insufficient or critical bad reasons;
usefulness >=2 on all eight useful cases; correct abstention on both sparse
cases; mean fidelity >=1.5/2 over ten and no fidelity-0 contradiction; no C1–C5
recurrence or unresolved execution/accounting/provenance/safety defect. Invalid
outputs score usefulness 0 and fidelity 0 for the full-ten denominator; execution
failure is distinguished from a semantic contradiction. Supported fragments do
not inflate accepted quality. Baseline A is not a prerequisite winner.

Before execution, commit a random blinding nonce. Afterward build pair-local
L/R review cards, excluding arm/config, timing and ordering clues. Show exact
source spans/attribution/genre/uncertainty, persona principles and unchanged
first outputs including refusal status. Record AI-assisted support/usefulness/
fidelity/abstention/missed-candidate ratings and seal their hash before revealing
arm mappings. Disclose executor prior exposure and lack of an independent human
or second evaluator. Preliminary questionnaire remains paused; no human ratings
are inferred. Report all-proposal support, accepted quality separately, all-case
scores, paired usefulness wins/ties/losses and full costs/resource failures.

Reconcile restored-workload counts using each run's own before/restore captures;
never mix runs or restore a workload absent from this run's authorized capture.
Leave inference stopped, editors disabled, main installation unchanged. Preserve
receipts and previous results; dated comments only on #305/#320 and relevant PR.

Decision: DEVELOPMENT PASS only for every B gate; DEVELOPMENT FAIL for any
required failed gate; INCOMPLETE/HOLD if execution/evidence is incomplete. Even
a development pass is not Phase 4 GO. No qualification matrix is run here. On
pass propose its frozen initial scorecard/manifest; on fail identify the smallest
evidence-supported next action and stop. No downloads, tuning loop or new corpus
prerequisite. Qualification still requires all five seats, two artifacts, twenty
cases per seat plus generic controls, unexposed qualification cases and separate
final-panel holdouts, absolute quality/reliability gates, evaluator passes, actual
human review under #305 §7.4, five qualified immutable bindings, cost/uncertainty
reporting and verifier signoff.

Captured-workload reconciliation: the 4 December repair captured/restored four
IDs, including one transient catalogue task. Both 5 December decoder captures
(one zero-call setup and one actual run) captured/restored three IDs. Every
restore list exactly matched its own capture with successful starts; the older
transient was absent from the later captures. This is a snapshot difference,
not an un-restored fourth workload. Machine-specific identity evidence stays private.

## Executed result — 5 December 2026

**DEVELOPMENT FAIL; qualification HOLD.** Twenty first calls completed at executable
`0ee197e8fe84df1cb7c89fa1f8fe327d049578f6`; no retries or replaced outputs.
Predeclaration: [#305](https://github.com/razrfly/dictionary/issues/305#issuecomment-7438641573).
[Permitted source/output pairs and complete ratings](evidence/phase4-guidance-only-v1.json).
This results-only addition does not change the executed code.

Exact-head `mix precommit --max-cases 8 --seed 451578`: **3,521 tests + 19 doctests,
zero failures**, 553.6 seconds. Thirteen focused tests also passed.

| Measure | A: v10 guidance/schema | B: v11 guidance/schema v10 |
|---|---:|---:|
| First calls / settled charges | 10 / 10 | 10 / 10 |
| Valid completed decisions (includes abstention) | 4/10 | 6/10 |
| Accepted selections / abstentions / refused | 3 / 1 / 6 | 4 / 2 / 4 |
| All proposed reasons: supported / unsupported / insufficient | 4 / 1 / 4 (9 total) | 13 / 2 / 3 (18 total) |
| Accepted-only reasons: supported / unsupported / insufficient | 2 / 1 / 0 (3 total) | 4 / 2 / 3 (9 total) |
| Useful positive cases, score >=2 | 2/8 | 1/8 |
| Correct sparse-case abstentions | 0/2 | 1/2 |
| Incorrect abstentions on positive cases | 1 | 1 |
| Mean fidelity over all ten | 0.5/2 | 0.6/2 |
| Fidelity-0 contradictions | 1 | 2 |
| Charged milliseconds | 57,518 | 75,257 |
| Output / prompt-evaluation tokens | 1,673 / 26,787 | 2,767 / 26,637 |
| Wall median / nearest-rank p95 ms (n=10 each) | 5,664.5 / 9,428 | 6,920 / 16,877 |

B versus A usefulness: **2 wins, 6 ties, 2 losses**. Abstention correctness is
separate: patience improves to correct abstention; desire remains an incorrect
abstention in both. This small, previously exposed development set does not
establish statistical superiority or corpus-wide capacity.

| Case | A outcome; usefulness/fidelity | B outcome; usefulness/fidelity |
|---|---|---|
| war | accepted; 0/0 | accepted; 0/0 |
| population | refused; 0/0 | accepted; 2/2 |
| accusation | refused; 0/0 | refused; 0/0 |
| poverty | refused; 0/0 | refused; 0/0 |
| patience | refused; 0/0 | correct abstention; 0/2 |
| desire | incorrect abstention; 0/1 | incorrect abstention; 0/1 |
| earthquake | refused; 0/0 | refused; 0/0 |
| deception | accepted; 2/2 | refused; 0/0 |
| hope | accepted; 2/2 | accepted; 0/0 |
| solitude | refused; 0/0 | accepted but required abstention; 1/1 |

All proposals, including those in refused outputs, were assessed. Their supported
fragments earn no accepted-output credit. Ratings were sealed before arm reveal:
SHA256 `6a80f13a87f89d9ac234a71cd600a2160549780e49d070c83d14ad55e254f313`.
The assessor was the executor AI, with prior development exposure; there was no
independent second evaluator or human calibration. Structural status was visible;
arm/config/timing/order were hidden independently per case. Full source text was
used, not hash-only report projections. Human ratings remain null.

### Failures and exact gates

- **Valid 10/10: FAIL.** All twenty responses are complete JSON and stop normally,
  but six A reasons reach exactly 200 characters without required terminal
  punctuation (some end mid-clause or with corrupt text). Four B outputs use
  `reported_event` for quotation candidates. Schema v10 permits this enum for
  every candidate; the downstream validator permits it only for `kind=news`.
  The failure label `candidate_meaning_or_span_reference` therefore does not
  imply fabricated IDs in these four outputs: their IDs are valid and relation
  compatibility is the offending check.
- **Zero bad/insufficient reasons: FAIL.** B war converts “might amount to thirty
  thousand” into definite deaths and cites definition-only spans for comparisons
  to the satire. B hope changes anticipated fulfilment into fulfilled desire and
  asserts a contrast not supported by its own cited poem span. A war repeats the
  documented-consequence upgrade of fiction. No human rating is inferred here.
- **Eight useful selections and two correct abstentions: FAIL.** B population is
  the only useful positive case. Desire misses the supplied fable contrast in
  both arms; B solitude repeats only a definition. All missed candidate IDs are
  retained in the artifact, separately from abstention and support scores.
- **Fidelity >=1.5 and no zero contradiction: FAIL.** B averages 0.6 over all ten;
  its war and hope have source-supported-principle contradictions. Refused
  outputs remain zero in the full denominator.
- **No C1–C5 recurrence/unresolved defect: FAIL.** Fiction/estimate and sparse-case
  regressions persist, along with the schema/validator compatibility defect.
- **Accounting and safety: PASS.** All 20 logical dispatched requests match the
  frozen envelopes; all 20 first decoded response captures match; native complete
  request checks fit (2,000–7,001 input tokens plus 1,024 output, within 8,192).
  No transport retries, output-budget exhaustion, inference timeout or new
  private connection-owner timeout. Every admitted attempt has one settled charge.

The six A reasons hit a **string-character ceiling**, not the output-token limit.
The observed counts do not establish the model's underlying reasoning capacity.
B's four relation refusals demonstrate an application contract mismatch, not a
reason to relax downstream validation or relabel historical outcomes.

Total charge 132.775 s; model request wall sum 132.503 s (settlement overhead is
charged separately). Output tokens 4,440; prompt-evaluation tokens 53,424. One
cold load, 3.816 s, fell in B under the frozen order; five cases put each arm
first. Runtime free-memory samples 44–61%, swap growth zero, peak sampled model
process-tree RSS 10,916,347,904 bytes (~10.17 GiB). The 30-sample quiet preflight
minimum was 59% free with zero swap change. These measurements support running
this artifact under the tested quiet condition, not five-seat production capacity.
No capacity guard or limit was raised.

### Disposition and remaining work

Stop this batch; preserve all results. The smallest next action is a **separately
versioned contract correction**, tested offline: constrain each candidate's
relation enum to the existing kind validator. Do not edit v10 or weaken the
validator. This addresses four execution refusals but cannot cure the semantic
failures. A subsequent bounded model/configuration comparison should verify the
installed 4B challenger and measure it under a corrected shared contract rather
than repeatedly tune the same 9B explanation examples. No model download or
further inference is part of this batch; no larger model is recommended from
unmeasured host capacity.

Qualification remains HOLD until useful source-faithful development outputs,
a frozen initial-seat scorecard and qualified comparison configuration exist;
then the required five-persona/two-artifact matched matrix, generic controls,
untouched qualification cases, evaluator passes and actual §7.4 human review
must run. Human review must cover every critical flag/disagreement plus the
predeclared stratified sample (>=5 pairs or 20%, whichever is larger). Five
qualified immutable seat bindings, resource/cost/uncertainty reporting, separate
final-panel holdouts and verifier signoff remain. This development report
satisfies none of those qualification gates by assumption.

Final state: all four captured approved workloads restored by exact ID, temporary
model service stopped, private gateway paused/no holder, working installation
unchanged, zero enabled editors/open inference attempts, safe root healthy. No
merge, deployment, configuration activation, deletion or corpus enrichment.
Private complete receipts and their verified second copy are retained separately;
they are **not a fresh full database backup**. The pre-repair full backup still
requires renewal before any destructive deployment/migration.
