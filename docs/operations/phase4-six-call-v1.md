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
