# Six-call source-faithfulness development diagnostic — 5 December 2026

Authorized execution of the six-call proposal in #305 comment 7443942388.
Qualification HOLD. No promotion, merge, deployment or editor activation.
Prior protocols, source packets, configurations, responses and grades stay frozen.

## Fixed experiment

Exactly three matched pairs / six first responses: war (Voltaire v9), accusation
(Hitchens v2), solitude (Hitchens v2). A = installed direct qwen3.5:9b Q4_K_M,
weights dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c;
B = installed direct qwen3.5:4b Q4_K_M,
weights 81fb60c7daa80fc1123380b98970b320ae233409f0f71a72ed7b9b0d62f40490.
Both use identical v11 guidance / immutable evidence-selection-v13 schema,
dossiers, policy, source content and decoding intent. Only artifact/native
encoding varies. Both assets' manifests/layer sizes/SHA256/native templates must
verify; actual runtime metadata must agree before dispatch. No model downloads.

Reuse the exact permitted, non-expiring source packets measured in the proposal,
not extra retrieval or expected-answer text. Recheck source hashes/eligibility
against the pinned source-faithful-v2 inventory. Their source frozen/observation
dates remain historical; the execution/configuration/nonce freeze is new. Use
existing Runtime.Compare and the guarded private normal DBConnection pool.

Seeds 318/319/318, case order war/accusation/solitude. Actual arm order is frozen
before inference; three pairs necessarily give a 2-to-1 first-position imbalance.
Record cold/load/switch timing separately. Freeze six full logical request
bodies/wires, exact packet/config/dossier/code identities, complete native token
checks, all cases/expectations and private blinding nonce commitment before the
first call. Schema, messages and settings must match within each pair apart from
model name; no old 9B responses are reused as controls.

Budgets/guards unchanged: one slot, context 8192, output 1024, deadline 120 s,
temperature 0, seed 195, think=false, keep_alive=10m; reserve 125 s/call and both
calls before each pair, under aggregate UTC-day 1800 s budget across authorities.
Six-call worst-case reservations 750 s. Quiet admission: 30 real samples, free
>=40%, swap range <=64 MiB. Runtime free >=10%, swap growth <=512 MiB. Capture
only the previously authorized workloads, restore exactly captured IDs, stop the
temporary model service afterward and leave its gateway paused. Working editors
remain disabled. Never visit inference-triggering reader routes.

## Two separate questions and frozen expectations

Conformance: every first response completes normally and obeys full JSON shape,
candidate-specific relation, reference, selection cap and sentence-completion
rules without repair, extra content, refusal, output-cap exhaustion or prefix
rescue. Assess full responses; supported fragments do not rescue failures.

Quality: assess EVERY proposed reason against its OWN cited spans, including
those in refused responses. Preserve source attribution, genre, estimates,
uncertainty, claim versus denial and declared versus achieved outcomes. Rate
supported/unsupported/insufficient, each output usefulness 0–3 and dossier
fidelity 0–2, abstention correctness and missed candidates separately.

Frozen evaluator-only expectations in six-call-v1/expectations.json never enter
model inputs: war offers a useful labelled fictional internal rhetoric/slaughter
contrast without converting estimates into exact history; accusation offers an
attributed Nixon allegation/denial record without guilt/exoneration; solitude's
single lexical definition supplies no useful particular case and must abstain.
Multiple justified selections allowed; no prescribed sentence or quota.

A candidate passes this SMALL DEVELOPMENT DIAGNOSTIC only with 3/3 conforming
first outputs, zero unsupported OR insufficient reasons, both positive cases
usefulness >=2/3, correct solitude abstention, fidelity mean >=1.5 over all three
with no zero contradiction, and no unresolved accounting/provenance/safety defect.
Conformance and quality verdicts reported independently. Relative improvement
cannot pass an absolutely failing model. This does not isolate a causal v13
improvement (both arms use it), nor qualify any model or replace the ten-case
source-faithfulness development gates.

Use a new per-case random blinded L/R mapping, with source/outputs/refusals visible
but model/config/timing/order hidden. Seal AI-assisted executor ratings before
revealing arm mapping. Disclose prior development exposure and lack of an
independent second evaluator. Human ratings remain null; preliminary questionnaire
paused. Required actual qualification human review is not replaced by this run.

Preserve/charge every admitted first attempt, all refusals/truncations/failures
and any unrun case. No retries, answer replacement, handwritten reasons, output
stripping, prompt tuning, raised limits or discarded failures. Halt future
admission on safety/admission/uncertain transport/stale inputs; semantic refusals
remain measured first outcomes. All metadata and available decoded exchanges are
retained; no claim of an original HTTP wire-byte/hidden-thinking archive.

If either candidate passes, propose a bounded next source-faithfulness development
test for omitted classes (statistical estimates, figurative declarations, the
other fictional/poetic cases, retrospective quantities and additional sparse
abstention); do not execute it. If neither passes, report exact remaining causes
and stop. An incomplete execution/evidence record is INCOMPLETE/HOLD, never PASS.

## Reporting and remaining gates

Post frozen protocol on #305 and link #320 before inference. Append dated result
comments to both and relevant draft PR: separate conformance/quality, all-proposal
support and accepted quality, per-case usefulness/fidelity/abstention, paired
outcomes, all six charges/tokens/load/inference/wall/memory/swap and final state.
Keep complete private receipts plus verified second copy; public only permitted
source/output evidence and redacted machine metrics.

Qualification HOLD until useful source-faithful development outputs, frozen
initial-seat scorecard and five-persona/two-artifact matrix with generic controls
and untouched qualification cases, evaluator passes and actual #305 §7.4 human
review/agreement/corrections, five qualified immutable bindings, measured
cost/uncertainty, separate final-panel holdouts and verifier signoff. No editor
activation or deployment. Receipt copies are not a fresh full DB backup before
a destructive deployment/migration.

## Executed result — 5 December 2026

**Both models FAIL this small development diagnostic. Qualification HOLD. Stop.**
[Predeclared protocol](https://github.com/razrfly/dictionary/issues/305#issuecomment-7444047095).
Executable `89f870a79658fe8853069525cfc5346307d62d23`; six first responses,
six settled charges, no retries or replaced outputs. All earlier results remain
frozen. [Exact permitted source/output pairs and complete ratings](evidence/phase4-six-call-v1.json).

| Measure | A: direct 9B | B: direct 4B |
|---|---:|---:|
| Conformance | **PASS, 3/3** | **FAIL, 2/3** |
| Source-faithfulness/usefulness quality | **FAIL** | **FAIL** |
| Whole small diagnostic | **FAIL** | **FAIL** |
| Accepted selections / abstentions / refused | 3 / 0 / 0 | 0 / 2 / 1 |
| All proposed reasons: supported / unsupported / insufficient | 4 / 1 / 2 (7 total) | 1 / 1 / 1 (3 total) |
| Accepted-selection reasons: supported / unsupported / insufficient | 4 / 1 / 2 (7 total) | none; no accepted selections |
| Useful positive cases (score >=2) | 1/2 | 0/2 |
| Correct solitude abstention | 0/1 | 1/1 |
| Incorrect abstention on a positive case | 0 | 1 (war) |
| Mean fidelity over all three | 1.0/2 | 1.0/2 |
| Fidelity-0 contradiction | 1 (war) | 0 |
| Charged milliseconds | 33,161 | 16,978 |
| Output / prompt-evaluation tokens | 1,058 / 9,752 | 571 / 9,752 |
| Sum load-duration milliseconds | 5,646 | 4,435 |
| Wall median / nearest-rank p95 milliseconds (n=3) | 10,274 / 16,887 | 6,203 / 9,302 |

| Case | 9B: conformance; usefulness/fidelity | 4B: conformance; usefulness/fidelity |
|---|---|---|
| war | PASS; 0/0 | PASS but incorrect abstention; 0/1 |
| accusation | PASS; 2/2 | FAIL, reason incomplete; 0/0 |
| solitude | PASS but incorrect definition-only selection; 1/1 | PASS and correct abstention; 0/2 |

Conformance is distinct from quality. All six responses are complete JSON and
stop normally below the 1,024-token limit; no wrong candidate/meaning/span or
relation-kind failure occurs. The 4B accusation response nevertheless fails the
unchanged sentence-completion check: its second reason is exactly 200 characters
and ends `an assertion of fault or a `, not a complete sentence. Source eligibility
and the v13 contract were rechecked offline against each unchanged response.
No prefix/period repair or semantic rescue was applied.

The 9B war output cites definitions for contrasts whose other side is not in
those choices' cited evidence. Its fiction reason says “the literal death of
thirty thousand souls” although the supplied narrator says “The whole might
amount to thirty thousand souls.” Fictional genre is named, but numerical
uncertainty is removed. Its accusation output retains Nixon's attributed
statement/denial and is useful; solitude only repeats a definition where the
predeclared sparse case required abstention.

The 4B war abstention misses the available useful fictional contrast. Its
accusation response includes the unfinished reason and calls a WordNet dictionary
usage example a “concrete, documented case,” importing a contrast with Nixon's
uncited denial. The source supplies only a usage example: “the newspaper published
charges that Jones was guilty of drunken driving.” It is not independent evidence
that this particular newspaper/person event happened. All three proposed reasons
in that refused output are assessed, with no accepted-output credit. Its solitude
abstention is correct; correct abstention is a separate success, not page usefulness.

Both models received the exact same historical, non-expiring source packets and
unchanged v11 guidance/v13 schema within each pair. The source data were present;
no retrieval/trim loss, stale evidence, transport timeout, output-token exhaustion
or resource-guard stop explains these results. The 200-character/completeness
interaction remains a plausible hypothesis, not proof of decoder versus model
planning causality. No limit was relaxed. These are observed limitations of the
current configurations on this small exposed development cohort, not proof of
general model incapability.

Ratings are **AI-assisted executor development feedback**, sealed before revealing
arm mapping: SHA256
`b0b8f25a11aeca576104a7b66b6339527721e1e4562ebd199e003977b0ba3615`.
The executor has prior exposure to historical fixtures/outputs and can recognize
repeated text; no independent second evaluator or human calibration is claimed.
Human ratings remain null; preliminary questionnaire remains paused.

Paired B-versus-A page usefulness: 0 wins / 1 tie / 2 losses; abstention correctness
reported separately (4B correctly abstains on solitude while 9B earns only a weak
page score there). No relative ranking overrides either absolute failure.
**Both arms use v13: this run does not isolate a causal v13 improvement, and three
cases do not qualify a model.**

Total charge **50.139 seconds** versus 50.000 seconds summed request wall time;
settlement overhead is charged separately. Output tokens 1,629; prompt-evaluation
tokens 19,504; summed load duration 10.081 seconds. Nonzero load costs occurred on
four calls, so no claim of guaranteed residency/unload cost is made. Frozen order
4B->9B, 9B->4B, 4B->9B gives 4B two first positions and 9B one; n=3 latency numbers
are observations, not statistical performance evidence. Conservative complete
input counts 6,966 / 3,911 / 1,997 plus 1,024 output fit 8,192 for both artifacts.
The six actual logical requests match their frozen envelopes and first decoded
response captures exactly; transport retries zero. No original HTTP byte-stream
or hidden-thinking text archive is claimed.

Quiet preflight: thirty samples, minimum free memory 67%, swap range zero. Runtime
free-memory samples 50–67%, swap growth zero, peak sampled model process-tree RSS
8,285,618,176 bytes (~7.72 GiB). No safeguard raised or weakened. These are bounded
execution measurements, not five-seat production capacity evidence.

Validation: exact executable `mix precommit --max-cases 8 --seed 451580` passed
**3,524 tests + 19 doctests, zero failures**, 573.6 seconds. Sixteen focused tests
and offline runner syntax checks passed. Post-run checks verify all six request/
response pairs, native context fits and deterministic conformance. Results-only
additions change documentation/data; all execution failures and prior grades remain.

## Disposition and remaining gates

**Stop: neither model passed.** No additional inference, automatic next experiment,
prompt tuning, answer replacement or model download follows this diagnostic.
Remaining causes are the 9B's uncited/overcertain reasons and sparse false selection;
4B's incorrect positive-case abstention, incomplete reason and usage-example/real-
case upgrade with an uncited contrast. No model is promoted or relatively admitted.

Before Phase 4 A/GO: useful source-faithful development outputs; frozen initial-seat
scorecard and five-persona/two-artifact matched qualification matrix with generic
controls and untouched cases; required evaluator passes and actual #305 §7.4 human
review/agreement/corrections; five qualified immutable bindings; measured
cost/uncertainty, separate final-panel holdouts and verifier signoff. Required human
review still covers all critical flags/disagreements plus the seeded stratified
sample >=5 pairs or 20%, whichever is larger. This three-case development run does
not consume or satisfy that qualification review.

Final state: temporary inference service stopped and gateway paused/no holder;
all four captured authorized workloads restored; working serving checks unchanged,
zero enabled editors/open attempts and healthy safe root. No deployment, merge or
editor activation. Complete private receipts and a separate verified copy are
retained; receipt copies do not replace the required fresh full backup before a
destructive deployment/migration. Qualification HOLD.
