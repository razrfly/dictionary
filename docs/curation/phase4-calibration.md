# Phase 4 preparation and calibration

This slice follows #318, #320 Phase 4 and #305 §7. It closes the scoring-validation
review finding on Phase 3. It does not declare qualified models, promote a
binding, enable an editor or publish a page.

## Scoring contract

New templates use `persona-judgment-v2`. Historical v1 drafts remain readable.
Every required rating has a declared type/vocabulary; all selected
(candidate, meaning, complete evidence-ID set) tuples require exactly one
assessment. Unselected candidates, foreign spans, duplicate or omitted choices,
modified response copies and mismatched source-inspection receipts are rejected.
Grounding summaries must agree with the choice assessments.

Draft records permit `unmeasured`. `EvaluationRecords.complete/3` requires:

- Identified, dated raters and explanatory notes.
- Completed v2 judgments with all required page and choice ratings measured.
- Exact response/candidate/span reconciliation.
- Explanation/source inspection receipts for selected outputs, matching the
  attempt, packet, explanation hashes and frozen source metadata. A rating
  cannot precede inspection.
- Outcome-appropriate dispositions: valid abstention is judged separately from
  an invalid/refused response; missing outputs remain failed/unassessable.

Completion derives semantic counts and binds the report to the exact judgments
hash. Forging `status: completed` cannot bypass the strict path. A completed
**scoring record** does not imply a qualified model. Failed/unassessable
responses remain separate; assessable-choice counts must not be presented as a
supported fraction over all proposed choices when invalid output is unavailable.

JSON schemas: `priv/curation/evaluation/persona-judgment-v2.schema.json` and
`persona-evaluation-manifest-v2.schema.json`. Structural schemas are supplemented
by application validation of response, source and cohort references.

## Review actual explanations while sources are available

Start `EvidenceReview` under a supervisor and pass its PID as `review_pid:` to
`Compare.run_evidence`. Only after the attempt settles does the runtime send a
validated selection, including its bounded explanation, into this memory-only
review window. Hidden reasoning and raw model responses are not sent.

`EvidenceReview.inspect_attempt(pid, attempt_id)` rechecks the fresh inventory
and source eligibility before returning the explanation and its exact source
spans together. Expiry, source withdrawal/change, or the bounded window prevents
further access and removes the entry. `forget/2` also removes the memory entry.
The returned receipt contains references/hashes, not source passages or reasons.
Non-synthetic durable attempt results still hash explanations, preserving the
Phase 2 source-retention policy.

A reviewer must actually inspect that paired view before rating reason support.
Retain permissible judgments, inspection receipts and references. Archive a
review panel only when its source license explicitly permits it; an inspection
window is not permission to retain expiring provider payloads. The bounded live
calibration uses actual installed English WordNet passages with their recorded
CC BY 4.0 attribution and license, read from the serving database in read-only
mode. It does not fetch providers or alter source content. Executor AI ratings
must be labelled as such; they are neither independent code review nor human
calibration. Human calibration requirements in #305 remain binding.

## Cohort separation

`EvaluationCohorts.declare(groups, prior_development)` normalizes and checks
three disjoint roles: `development`, `qualification_holdout`, `panel_holdout`.
Previously used development cases cannot become holdouts. Empty holdout groups
mean **not yet declared**, never permission to collect a holdout run. A label
includes the hashed predeclaration; manifest validation rechecks membership.

Create v2 manifests with `cohort:` from `EvaluationCohorts.label/3`. Completed
scoring cannot use legacy manifests with an ambiguous hard-coded scope.
Final-panel cases are refused by this seat-comparison path. Freeze the actual
qualification cohort before collecting qualification results and keep final
panel holdouts separate from all development/model-selection work. The original
12 development words plus bank and solitude are already used cases, not fresh
holdouts. This preparation does not silently select or consume new holdouts.

## Investigate the 4B decision inconsistency without changing history

`evidence-selection-v1` remains unchanged. Experimental
`evidence-selection-v2` expresses the already-required decision/selection
invariant directly in the generation grammar: select requires at least one
selection; abstain requires an empty selection array. Independent validation is
unchanged and still rejects inconsistent, stale, wrong-sense or invalid-ID
output. This is a new immutable model configuration/hash and bot binding, not
an edit to an existing model row or dossier.

The first real development run retained the v1 decision contradiction, a valid
4B/v2 abstention and a 9B/v2 source-reference refusal. No explanation was
available to score from those outputs. Experimental `evidence-selection-v3`
also binds each candidate's allowed meaning and span IDs in its generation
branch. It creates new model configurations; the independent validator remains
the acceptance authority. Empty packets can only produce an abstention.

A development comparison may contain 4B/v1, 4B/v2 and 9B/v2 on one identical
real-evidence snapshot, all with the same dossier, seed, temperature and limits.
Each arm's complete schema/request is measured using the verified installed
GGUF tokenizer and native template. A subsequent v3 pair may require a smaller common packet to fit its complete
request; do not compare quality or latency across different cuts as a matched
experiment. These small diagnostics cannot establish a
winner, quality, broad coverage or qualification. Freeze any chosen changes
before the qualification cohort is exposed; do not tune on holdouts.

The v3 diagnostic also exposed output-budget exhaustion on the larger model.
Development-only `evidence-selection-v4` caps a ballot at three selections,
matching the current default highlight count while keeping the full available
inventory and the 200-character reason cap. Independent runtime validation also
checks this bound. This is a declared, newly hashed experiment, not a change to
live policy or a qualified assignment. It keeps the 1,024-token output reserve,
8K context, call deadline, budget and memory guards unchanged. Its quality tradeoff
must be evaluated before freezing a qualification contract.

The v4 development result still required shape rejection. Development-only
`evidence-selection-v5` additionally bounds each evidence-ID array to that
candidate's available span count; the validator already forbids repeated spans.
This prevents generation from spending output tokens repeating the same reference.
Opt-in parsed-final-output diagnostics are restricted to non-expiring installed
WordNet CC BY 4.0 material. Hidden reasoning is never captured, and this exception
cannot archive expiring provider payloads. These diagnostic results remain
preparation evidence, not a qualification run.

## Before the matrix

Run full precommit in a private test partition. Demonstrate a complete real
explanation/source inspection and scored-record validation cycle. Obtain the
required human calibration, freeze the 20-case development/qualification
manifest and generic controls, and stage calls within the existing daily budget
and eight-arm cap. Preserve all failures. Use the proven quiet operating window,
restore only captured competing workloads, and confirm stopped inference and
disabled editors afterward. The final panel holdouts remain reserved for Phase 7.

## Explanation repair after development scoring

The v5 real-source cycle exposed unsupported detail, a dictionary usage example
misdescribed as documented reporting, and three reasons ending unfinished at the
200-character limit. Experimental `evidence-selection-v6` preserves the v5
schema and adds an explicit versioned system instruction: prefer a complete
sentence under 120 characters, cite only supplied passages, preserve source genre
and sense, and abstain when the lens has no useful selection. Both common-cut
measurement and dispatch use the same request builder, including this guidance.
The independent v6 validator refuses reasons without terminal sentence punctuation;
this conservative completeness check cannot establish semantic support. Source
inspection and blinded scoring still decide whether an explanation is grounded.
Historical v1–v5 prompts, bindings, outputs and failures remain unchanged.

The local command helper's startup failure was reproduced with the missing desktop
working directory. Commands succeed with the existing external worktree specified
explicitly; no replacement checkout or internal database is created. The preserved
7cb6f8d full-precommit log subsequently confirmed 19 doctests and 3,502 tests,
zero failures. That result applies to that head, not to the subsequent v6 change.

The first v6 lexical pair validly abstained on both artifacts; it cannot prove
explanation quality. A second development pair added two exact spans of the
actual Candide Chapter III opening (1918 edition, Gutenberg 19942), explicitly
labelled satirical fiction, to the installed lexical inventory. The accepted v6
reason was complete but incorrectly attributed a literal/figurative campaign
contrast to those spans. This failed explanation is preserved.

Experimental `evidence-selection-v7` adds candidate-local support: every clause
and comparison must follow from that selection's cited spans, not background
knowledge or uncited dictionary senses. Explain concrete passage content and its
editorial value; preserve fiction/satire status. The independent completeness
check and semantic review remain separate. This is a new development experiment,
not qualification or a threshold change. Stale-source refusals retain their exact
`packet_stale` disposition. Holdouts remain unconsumed.

The helper recovery restored its missing desktop directory as an empty directory;
no checkout/database was copied there. The executor rejected a symlinked writable
root, so the newly created link was preserved under a separate name. Command and
filesystem helpers both started afterward. Continue running project commands in
the actual external worktree, not the empty helper directory.

The v7 pair produced complete sentences but retained an unsupported nonviolence
claim and ambiguous “documented” wording for fiction. It is not a semantic pass.
The inherited v6 text still steered toward comparing senses while v7 required
candidate-local support. Development `evidence-selection-v8` replaces that guidance
with one consistent instruction: short complete reasons, concrete cited detail,
source genre preserved, lexical examples establish usage rather than real-world
properties, and fiction does not document actual events. It retains the v5 schema,
three-choice bound, independent completeness check, context/output limits and all
resource guards. Historical requests remain unchanged. V8 is still a development
experiment: inspect and score actual output before claiming a repair. An
interrupted f292851 precommit is not a completed full-suite result; run the full
check on the final revision. No holdout is used to tune these changes.

The owner supplied an explicitly AI-assisted assessment of the v7 pair: the
fiction rationale was unsupported as written, the nonviolence claim insufficient,
overall usefulness 2/3 and fidelity 1/2. This is retained as supplied AI-assisted
calibration, **not an independent human rating**. Corrected editorial explanations
are separate artifacts and earn no model-performance credit. The development
fixture `priv/curation/evaluation/calibration/source-genre-v1.json` preserves the
source passages, original failures, assessment origin and editorial revisions.

Development `evidence-selection-v9` adds these genre corrections as explicitly
labelled style examples, never extra source facts, and requires preservation of
estimates/uncertainty. It inherits the consistent v8 instruction, not the conflicting
sense-comparison guidance. Actual v9 output must be inspected separately; corrections
to an earlier output cannot qualify its original model response. No qualification
or final-panel holdout is used. Final full precommit must follow this last change;
incomplete intermediate test logs are retained but are not passes.
