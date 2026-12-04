# Phase 3: dossiers, bindings and a non-publishing evaluation bench

Contracts: #318, #320 Phase 3 and #305 M1–M2. This work does not implement
panel ballots, admission/promotion, consensus, publication or Phase 4 model
qualification. Deployment and editor enablement remain separate decisions.

## Five reviewed lenses

`Agents.PanelDossiers` compiles these immutable versions:

| Seat | Version | Editorial question |
| --- | --- | --- |
| Voltaire | v9 / voltaire-evidence-v1 | What documented contradiction exposes dogma or pretension? |
| Hitchens | v2 / hitchens-evidence-v1 | What evidence tests the claim and its strongest counterargument? |
| Bierce | v2 / bierce-evidence-v1 | Where do professed principles differ from documented interests? |
| Vonnegut | v1 / vonnegut-evidence-v1 | What institutional absurdity has concrete human consequences? |
| Le Guin | v1 / le-guin-evidence-v1 | Whose perspective makes an assumed arrangement questionable? |

Each carries sourced passages, edition/locator/rights information, contrasting
choices, blind spots, abstention and voice constraints. These are interpretive
selection principles, never simulated authorial opinions. Missing bibliographic
precision is disclosed, including the museum's unlocated introductory Vonnegut
quotation. Existing persona files and historical instructions remain intact.
Human calibration of these lenses against actual model selections is Phase 4;
a source review is not evidence that a model embodies a persona.

## Immutable seats

The existing configuration-member table now has nullable legacy-compatible
`model_config_id`, `bot_actor_id` and `binding_hash`. New bound rosters require
exactly five distinct profiles, weight one, compatible instruction versions and
binding-specific bot identities. Legacy all-unbound manual rosters retain their
original hashes. Partial binding is refused by the service and database.

A binding hashes the profile ID/version, dossier manifest hash and immutable
model configuration hash. The model row already pins weights/manifest,
quantization, runtime/native template, generation settings and output contract.
The frozen roster exposes the model and dossier hashes and instruction version.
A changed model or dossier needs a new model configuration, actor and roster
version. Old members, model rows and dossier versions are immutable. Actors
carrying binding metadata cannot be relabelled or deleted. Existing shared
actors are never renamed. Shared artifacts across seats and mixed-artifact
rosters both work; two models of one persona are experimental arms, not votes.

Prepare these in a dedicated acceptance database only, through `Profiles`,
`Provenance.register`, `SeatBinding.actor_metadata` and
`Configurations.create_version`. Sources remain inactive, configurations remain
manual drafts, and `editor_enabled_version_id` stays null. Preparing a dossier
never admits it in the serving installation. Migrations have only been exercised
in disposable private test databases; do not apply them to the working database
as part of an evaluation.

## Bench API and versioned records

This extends `Runtime.Compare`, not a second attempt store or inference loop.
The old pilot CLI and all its fences remain available unchanged.

1. Register installed artifacts with the selected dossier's exact instruction;
   registration reads and verifies the served manifest. Never silently pull or
   substitute a model. Bind each experimental arm to an exact profile version,
   model row and bot actor. `SeatBinding.valid?` and `dossier_matches?` must pass.
2. Call `Compare.freeze_evidence(batch_id, inventories, arms, opts)`. Supply
   `now:`, an explicit `seed:` and `context_options: [python: ..., assets: ...]`
   for the verified offline tokenizer/native template. Each arm has `label`,
   `config`, `dossier` and `binding`. A batch contains 2–8 arms of ONE persona.
   Prefer two or four arms. It has an explicit development-page inventory;
   this does not relax the legacy pilot guard or pretend to be unseen holdouts.
3. The common category-preserving cut measures every complete request, including
   dossier, native template, the exact-ID structured output schema and output
   reserve. Character estimates cannot authorize inference. Expiring or changed
   evidence must be retrieved again, never archived for reproducibility.
4. Call `Compare.run_evidence(batch, opts)` with the fresh `inventory` reader,
   requesting operator's actor ID, context options and the service's existing
   authoritative endpoint options. It requires editors off and a fresh batch ID.
   Arms run back to back through `Runtime.compare_evidence`, the existing
   readiness/authority checks, one-slot gateway, budget ledger and memory/swap
   guards. Seeded rotations counterbalance order across pages without changing
   global random state. There is no publishing path; database comparison fences
   also prohibit proposals/publications citing these attempts.
5. Freeze `EvaluationRecords.manifest(batch, code_sha: ..., machine_manifest_hash: ...)`
   before dispatch. Export `EvaluationRecords.report(report, manifest)` using JSON
   and require `EvaluationRecords.validate(manifest, export, judgments) == :ok`.
   Checked-in JSON schemas are under `priv/curation/evaluation/`.
   `Compare.evidence_export(report)` is the lower-level result adapter. Its record version is
   `persona-comparison-v1`; judgment templates are `persona-judgment-v1`.
   Keep the private identity/run export separate from the blinded judgment file.
   Arm IDs in judgments are opaque hashes, without model names/config IDs.
   Exports retain candidate/source references and hashes, dossier and binding
   hashes, complete model settings, attempts/run IDs, timestamps, failures,
   planned/completed/valid denominators, latency, load durations and memory
   samples. Generated reasons from explicitly synthetic-only packets can be retained for
   blinded fixture scoring. Other reasons are hashed in durable attempt records so copying
   an expiring source passage into a reason cannot extend source retention.
6. Semantic ratings (grounding, usefulness, fidelity, correct abstention and
   temporal relevance) start as **unmeasured**. A human must supply an identified,
   dated judgment using the rubric; schema validity is not semantic quality.
   Boundary memory samples are not a peak: the existing benchmark sampler now
   records per-arm process-tree RSS every 250 ms. Null means unmeasured.
   Record switch/cold/warm conditions separately; load and end-to-end wall
   duration do not isolate unload-only cost. Missing
   measurements remain labelled unmeasured rather than zero.

`evidence-selection-v1` distinguishes literal evidence, attributed reports and
labelled editorial analogy. It checks exact candidate/meaning/span associations,
not truth or usefulness. Exact-ID enums improve structured generation; independent
validation still rejects cross-candidate evidence IDs, duplicate selections,
wrong senses, stale evidence, tool calls, output truncation and unknown fields.
Diagnostics contain fixed codes, never generated text or invented IDs.

## Operating and acceptance fences

Before a real smoke, establish a documented quiet window and verify the working
installation has no open attempts or enabled editors. Never use the shared
PostgreSQL cluster or change the serving authority to make a test pass. An
isolated run directory can bind the same stopped physical listener to a private
acceptance database while the serving gateway remains paused and its marker
unchanged. Start only after verifying no listener/runner remains. Stop through
`ServiceProcess.stop` in an `after` block, recover only from confirmed stop
proof, and record final paused/no-holder/no-listener state. Restore any explicitly
approved competing workloads. Never weaken swap/free-memory guards or repeatedly
retry a failed resource envelope.

Run `mix precommit` with `MIX_ENV=test` and a private `MIX_TEST_PARTITION`.
The synthetic suite exercises all five lenses and checks zero proposals and
publications. Phase 3 also requires a small real comparison between two verified
artifacts under the same persona/evidence, with honest failures and resource
measurements. A failed/paused second arm is not a two-artifact pass. No 200-call
qualification matrix, persona promotion or autonomous publication is claimed.

Carry forward: approved manual identity exceptions remain exceptions; retrieval
uses both crowd sources with Urban Dictionary preferred; the full recovery
backup predates identity repairs, so take a fresh quiet backup before any
future destructive deployment/migration. #304 stays Phase 6 and #313 stays the
retained Phase 2 repair; neither is merged here.
