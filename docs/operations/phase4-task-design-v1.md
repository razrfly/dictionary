# Phase 4 task-design review — 5 December 2026

Status: DEVELOPMENT FAIL retained; qualification HOLD. Proposal only: no inference.
Previous protocols, first outcomes and grades remain immutable. All judgments here
are AI-assisted executor analysis, not independent human calibration.

## What the actual failures establish

The six first responses all completed normally, with complete JSON and valid
candidate/meaning/relation references. There was no stale packet, output-token
exhaustion or runtime resource halt. Evidence was available in the packet; some
reasons did not cite the evidence necessary to support their own contrasts.

| Frozen case / artifact | Demonstrated failure | Relevant principle / diagnosis |
|---|---|---|
| war / 9B | Two lexical reasons import contrasts from uncited fictional material; the fiction reason removes a numerical estimate and shifts an attributed adjective. | Voltaire v9 requires both sides supported and satire distinguished from fact. Correct candidates can carry unsupported reasons. This is not a wrong-sense or missing-retrieval failure. |
| war / 4B | Valid abstention despite useful, supplied fictional contrast. | Incorrect positive-case abstention; no reason was supplied, so its hidden cause is unknown. |
| accusation / 4B | One reason stops unfinished at the 200-character bound; another upgrades a dictionary usage example into a documented event and imports an uncited denial contrast. | Hitchens v2 prefers particular sourced cases. Structural incompleteness and semantic overstatement are separate. Normal completion and unused output tokens rule out output-token truncation; the character-bound interaction is still a hypothesis. |
| solitude / 9B | Faithful lexical repetition misses the frozen expectation of abstention. | Hitchens prefers particular cases, but does not categorically prohibit definitions. The old packet did not identify a fixed lead. This is an editorial-fit/task-clarity ambiguity, not a false fact, wrong sense or general incapability. Original FAIL remains. |

9B's accusation response demonstrates useful attributed curation in one case;
3/3 conformance establishes reliability only for these three requests. Neither
establishes general source faithfulness or five-persona capacity. 4B's correct
sparse abstention does not rescue its other failures. Parameter count alone does
not explain either result. No evidence proves the 200-character limit causes
semantic overstatement; retain the limit and sentence-completion rule.

An independent implementation gap was found: historical validation accepted
missing/unknown completion reasons when done=true. New immutable
`evidence-selection-v14` requires explicit done=true/done_reason=stop. It aliases
exactly the existing v13 schema and v11 guidance; no active configuration changed.
All six historical responses already say stop, so this fix explains none of their
failures. Offline replay is not a successful new model observation.

## Practical paths

**Choose a staged development comparison.** Same installed direct 9B and persona
can first nominate evidence, then explain or reject it. This tests whether separating
the commitments improves faithful curation. The stages are correlated, not
independent witnesses. It adds a call, validation, loading and occupancy; benefit
must exceed that cost. Both stages still use the same sourced persona dossier.

**Defer a stronger model.** Read-only inventory found only installed 4B and 9B
artifacts. Their existing runtime/template/tokenizer/quantization receipts are
verified foundations, not proof another artifact would fit. Current read-only
headroom is not a quiet admission test. No specific stronger installed compatible
configuration is verified; do not invent one, download or upgrade anything.

A simpler single-call redesign is plausible, but combining simplification with
staging would confound this experiment. Keep the current corrected single-call
schema as control. Explicit fixed-lead context is common to both arms.

## Proposed protocol: task-structure-development-v1

Hypothesis: separating persona-based evidence nomination from bounded explanation
improves complete-case source faithfulness without losing useful selections or
correct abstention, using the same installed direct 9B.

This is a protocol proposal, not a dispatch-ready staged implementation. Before any
future inference authorization: implement stage contracts/capture and immutable
chain verification; add focused offline valid/invalid tests; verify exact source
receipts/rights, authoritative holdout exclusions, artifact/runtime identity and
complete native request fits; freeze all schemas, messages, packets, bindings,
expectations, order and nonce commitments on #305 and link #320. Stop if any
prerequisite fails. No model calls are authorized by this document.

### Fixed and treated variables

Both arms: qwen3.5:9b Q4_K_M installed artifact
`dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c`,
same verified runtime/native template/tokenizer, source policy, packet, persona
version, complete-request budgeting and explicit-normal-completion semantics.
A uses v11 guidance and v13 schema through v14 completion validation.
B uses the same full packet/dossier/policy in both calls; the single treatment is
factorizing nomination and explanation, including necessary stage-specific task
and schema instructions. No claim that stage prompts remain byte-identical to A.

One immutable pipeline binding pins B's artifact, dossier, policy, protocol and
stage subcontracts. Record the same binding and packet hashes in both requests;
validate the chain. Do not silently give stage 2 another model/configuration.

B stage 1: candidate-bound IDs, exact meaning IDs, span IDs and allowed relation,
no reason field; schema otherwise derives from current corrected selection shape.
Full persona instructions apply to choosing, not generic relevance extraction.
Replace only the task-specific demand to write reasons with selection-only task
instructions; do not issue contradictory reason requirements.

B stage 2: full same packet and persona plus validated nomination commitments.
Can retain or reject whole nominations, cannot add/change candidate, meaning,
spans or relation. Final selections add reasons under the corrected v13 contract,
200-character limit and sentence-completion rule. Rejected nominations are audited
separately. No handwritten reason, post-generation claim stripping or replacement.
Only a complete valid final response can become a ballot. Invalid stage 1 or 2
fails the entire case; a good fragment never votes. Valid stage-1 abstention is a
complete abstention with no stage-2 call. Incorrect abstention still fails quality.
Noncritical weak nominations may be rejected in stage 2, visibly; wrong-sense,
rights/provenance or structural violations fail the whole case. Report every
intermediate error, including errors filtered out. Qualification gates unchanged.

### Fresh development cases and predeclared expectations

Each packet includes a read-only fixed lexical lead outside the eligible highlight
set. Both arms see identical context. All three have nonempty eligible candidates;
none makes abstention a grammar-forced answer. No expected prose is supplied to
models. Exact text/hashes and source metadata are retained privately.

1. **flattery**, excessive/insincere praise (OEWN 06708324-n), Voltaire v9.
   Fixed lead from OEWN. Eligible Aesop Fox and Crow fable from the 1919 book:
   one candidate, two cited contiguous spans covering flattering praise and its
   cheese-loss consequence. Useful outcome selects this supported internal
   praise/consequence contrast, labels it fiction/fable and avoids real-world
   animal psychology or moral universals. Both contrast halves must be cited.
2. **distance**, spatial separation (OEWN 05091408-n), Hitchens v2.
   Fixed OEWN lead. Eligible dated NASA Hubble report, 16 January 1991, updated
   webpage 20 March 2025: LMC distance measurement, researcher-attributed value
   and within-five-percent accuracy. Useful outcome selects the dated measurement
   as a case, preserves research attribution and uncertainty; it may omit the
   numerical value, but cannot call it exact/current or invent a confidence level.
   Distinguish article publication from webpage update.
3. **gratitude**, thankfulness/appreciation (OEWN 07519582-n), Hitchens v2.
   Fixed OEWN lead; eligible generic lexical usage example, with its lexical genre
   and absence of identified event/person/date explicit. It adds no particular
   documented case or useful contrast beyond the fixed lead. Expected abstention;
   never turn a dictionary example into an actual event. No fabricated weak news
   or forced-empty candidate list.

These are development data. Available preserved registries were checked without
revealing protected identities; authoritative exclusions must be rechecked before
freeze. Flattery/distance/gratitude and additionally inspected modesty/humility/
caution/prudence/age are now development-exposed and cannot be unseen holdouts.
Old war/accusation/solitude are offline regressions only, not fresh comparisons.

Sources: [Aesop, Fox and Crow](https://www.gutenberg.org/files/19994/19994-h/19994-h.htm),
[NASA dated report](https://science.nasa.gov/missions/hubble/nasas-hubble-space-telescope-establishes-accurate-new-distance-measurement-to-neighboring-galaxy/),
[NASA use policy](https://www.nasa.gov/nasa-brand-center/images-and-media/),
[Open English WordNet](https://en-word.net/).
No images/third-party assets are needed. Revalidate exact rendered excerpts and
source eligibility before future dispatch; planning excerpts are not original
HTTP-byte receipts. Any material source change requires a new predeclaration.

### Order, calls and limits

Three matched complete-case pairs, in the order flattery/distance/gratitude.
Freeze A/B order A-B, B-A, A-B (explicit 2:1 imbalance); B's stages contiguous.
Each arm receives one first attempt per required stage. No retry or prefix rescue.
Six unconditional calls (A and B1 per case), zero to three conditional B2 calls:
**maximum nine calls**, not nine guaranteed. Skip B2 only for valid abstention or
invalid B1; retain why it was skipped. Invalid B1 is not an eligible abstention.

Unchanged per-call settings: one global slot; context8192/output1024;
temperature0/seed195/think=false/keep_alive10m; deadline120s/reservation125s.
Maximum reservation1125s; reserve375s before each matched complete-case block.
Charge all attempts, loads, stages, validation and observed total occupancy under
existing accounting; separately report end-to-end wall time and loading. No
concurrency or bypass of the aggregate UTC-day1800s cap. Recheck all authorities
and current-day charge before dispatch; proposal is not an admission receipt.

Before inference, native-token-check every A/B1 request and B2 maximum envelope
(full packet, dossier, schema, commitment combination); reserve full output and
existing overhead. Refuse impossible requests rather than trim/change evidence.
Actual B2 must also fit; precheck must not spend an inference call.

Quiet admission unchanged:30 real samples,free>=40%,swap range<=64MiB;
runtimefree>=10%,swapgrowth<=512MiB. Stop future admission for resource guard,
stale source/hash, identity mismatch, uncertain transport, accounting ambiguity or
budget shortage. Preserve all first outcomes and unrun cases; incomplete remains
INCOMPLETE/HOLD. Any future workload pause needs current scoped authorization;
this review changes no workload. Inference stopped afterward/editors disabled.

### Scoring and decision, frozen before dispatch

Blind A/B independently per complete case; hide stage/model/order/cost identifiers
from final-output raters until initial AI-assisted ratings are sealed. Audit
intermediate stages separately afterward. No inferred human ratings or preliminary
questionnaire. Human review remains mandatory for actual qualification outputs.

Separate conformance, source support, usefulness0-3, fidelity0-2, abstention and
whole-case total cost. A whole arm passes only with all3 complete valid cases,
zero unsupported OR insufficient final reasons, preserved attribution/genre/
uncertainty, usefulness>=2 on BOTH positives, correct gratitude abstention,
meanfidelity>=1.5 with no0 contradiction, no rights/provenance/safety defect.
All-abstain fails. Rejected nominations and refused fragments remain reported;
their semantic ratings cannot rescue structural failure. No qualification
all-proposal threshold is waived by this development comparison.

Favor B only if it meets ALL absolute gates and adds at least one useful faithful
complete case or removes a baseline critical reason error without usefulness loss.
Report extra occupancy/latency explicitly; success permits proposing broader
source-faithfulness development, never qualification/promotion. If both pass equally,
prefer simpler A; split benefit unproven. If neither passes, reject this repair
hypothesis and stop, identifying measured residual errors before proposing a
compatible model/configuration experiment. No automatic tuning/download. Missing
records, incomparable contexts or incomplete execution are inconclusive/HOLD.

## Remaining gates

Useful source-faithful development; frozen five-persona matched qualification
matrix and generic controls using untouched qualification cases; evaluator passes
and actual required human review/agreement/corrections; five qualified immutable
bindings; measured cost/uncertainty; final-panel holdouts and verifier sign-off.
No deployment, merge or editor activation. Receipt copies are not a fresh full
backup before destructive deployment or migration.

## Offline implementation verification

Implementation head `f21d5468bbf5174e56789ac01a600105c62bb413`:
`mix precommit` completed: **3,527 tests + 19 doctests, zero failures**,
539.0 seconds; nine focused tests passed. Code review checked historical contract
preservation, unchanged schema/messages and refusal on missing/unknown stop metadata.
All six archived responses replayed with identical v13/v14 contract results:
five valid, one sentence-completion refusal; all six explicit normal stops.
No historical grade changed and no new model observation occurred.

Read-only final checks verified the unchanged serving checkout/database, zero
open attempts/editors, paused inference services, stopped model listener and
healthy safe root. Private receipt copies retain source pairs, exact outputs,
artifact inventory, read-only headroom and the development exposure register.
No workload was paused or resumed in this offline task.
