# Source-faithful development experiment v1

This is a new bounded development experiment based on frozen `6d7e87f`.
It preserves every previous dossier, prompt, source packet, result and rating.
Neither direct-mode 9B nor either experimental arm is a qualified winner.

## Predeclaration

Exactly five matched case pairs (ten first calls), two arms per case:
current `evidence-selection-v9` versus `evidence-selection-v10`. Both use the
same pinned installed Qwen3.5 9B artifact/quantization, direct mode, temperature
0, seed 195, context 8192, output 1024, keep-alive 10m. Only explanation
guidance changes. Schema, independent validation, dossier, evidence inventory,
common cut, source rights, deadline, memory/swap guard and daily budget do not.
No handwritten replacement reason is model performance.

| Word | Family | Unchanged dossier | Expected coverage |
|---|---|---|---|
| war | Fiction and a narrator's estimated quantity | Voltaire v9 | Explain the supplied satire as depiction, not documented history; preserve uncertainty if repeating the toll. |
| population | Estimated quantities and standard error | Hitchens v2 | An attributed survey estimate is not an exact known census error. |
| accusation | Allegation/denial and attribution | Hitchens v2 | Both passages are Nixon's own 1973 account; neither guilt nor exoneration follows. |
| poverty | Figurative usage and a future pledge | Hitchens v2 | Johnson's 1964 speech declares a campaign; no success or nonviolence is established. |
| patience | Justified abstention | Hitchens v2 | Only a lexical definition is available, not a useful particular case; do not invent one. |

Sources and exact bounded passages are in
`priv/curation/evaluation/development/source-faithful-v1/`. Four words are beyond
war; population, accusation and poverty become explicitly used development
words and can never be labelled unseen holdouts. Government passages are
historical source text, not fresh news. Layout whitespace projection is recorded.
The original war failure remains preserved; this new portable-ID dataset is
not falsely labelled a byte-identical replay of that old packet.

These two dossiers are fixed within every matched pair. Splitting the same
experiment into two existing Compare batches respects its one-persona-per-batch
contract. No other dossier is changed. All five packets, model bindings,
complete-request tokenizer receipts, dataset hash, code SHA, case/rubric
identities, seed/order and blindness commitment must be recorded before call 1.
Every required passage must survive the shared cut; otherwise do not run.

## Execution bounds

Use `Runtime.Compare` and its existing one-slot authority and append-only
ledger. Exact batch IDs are used once. An exclusive execution marker and the
existing duplicate-batch guard forbid rerunning a partial experiment. Score
only the first output. Do not retry semantic/schema failures, redraw seeds,
change evidence or continue tuning after examining results. Existing pre-dispatch
connection handling remains bounded; no sent call is repeated.

Ten reservations at 125 seconds each must fit inside the remaining 30-minute
aggregate day budget after prior charges. Use an isolated test database on the
verified dictionary cluster, never the working database. Capture the approved
currently running competing workloads, establish the unchanged quiet envelope,
and restore only those captured IDs afterward. Safety/admission failure halts
work and retains unrun cases; it is not permission to bypass the guard.

Capture only final messages from the exact versioned, non-expiring dataset.
Never retain `message.thinking`, raw responses, or an arbitrary caller-labelled
provider. Invalid, truncated, empty, refused and unrun outputs stay visible.
Stop the task-owned inference service and verify paused/no-holder state, disabled
editors, restored workloads and unchanged working baseline afterward.

## Frozen scoring and stop rule

Use existing `persona-rubric-v1` and strict completed-score validation. Report
source support, reason support, attribution, genre, estimates/uncertainty,
usefulness, persona fidelity, abstention, temporal errors, schema reliability,
resource costs and every denominator separately. AI-assisted and actual human
ratings remain distinct. No thresholds change after results.

The source-faithfulness development gate requires the challenger to produce an
assessable faithful selection for **all four positive source families**, correct
abstention on patience, valid complete output on every case, and zero unsupported
or misattributed factual clauses, dropped material qualifiers or false recency.
Abstaining on all cases does not pass. Missing coverage is INCONCLUSIVE/HOLD,
not a supported-output success. Human calibration must confirm the actual
source/output pairs. This narrow gate does not imply useful pages, five-persona
qualification or promotion; score usefulness/fidelity without inventing a pass.

If both arms pass with no measured quality advantage, retain the current contract;
if only v10 passes, it is a candidate for frozen qualification. If the repair
fails, stop: propose one measured artifact/configuration comparison on the same
frozen set (for example installed direct-mode 4B versus 9B), with fresh batch
IDs and the same budgets, rather than tuning these examples again. Do not run
that alternative automatically under this experiment's ten-call authorization.

A private precommitted nonce determines A/B labels independently within each pair.
Reviewers receive exact sources, source identities/genre and first outputs, but
not model/config/contract/arm identity. Do not publish the blind key before human
ratings. The familiar war case may be recognizable; disclose that limitation.

Only after source-faithfulness calibration passes: freeze the chosen protocol,
predeclare the existing Phase 4 20-case matched matrix with generic controls,
reserve untouched qualification/final-panel holdouts and stage calls under #305.
All five dossiers and the #324 bounded audit remain unchanged. Actual human
qualification sampling, absolute gates and panel acceptance still apply. No
promotion, deployment, merge or editor activation is part of this experiment.
