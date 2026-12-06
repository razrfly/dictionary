# Phase 4: one model operation at a time

Status: isolated offline implementation. No live loading or inference acceptance
is implied. Qualification stays HOLD and all MVP evidence/quality gates remain.
This change needs reviewed deployment and compatible workers before operational use;
it has not been installed in the serving checkout.

## Shared operation slot

`Runtime.Lifecycle` pins one PostgreSQL connection and obtains a session advisory
lock derived from the bound database/cluster/service authority. Runtime admission,
dispatch, residency checks, unload/switch, inference, post-call verification and
settlement occur inside it. The benchmark cold-unload boundary uses the same lock.
Busy workers receive `slot_busy` and defer without sending a model request. This
is not an Ollama-side queue or an automatic inference retry.

The existing Gateway holder, fence, lease, quarantine and accounting remain the
durable authority after a worker crash. A socket timeout never frees an uncertain
operation. The new operation deadline covers unload, inventory and generation;
it cannot add another full generation deadline after switching. A safety pause
is committed atomically with completion, before another worker can be admitted.

Only cooperating workers using this entry point are serialized. Direct HTTP
clients bypass the protocol; it is not an OS/network isolation boundary. A
foreign database/service marker is rejected. No additional server is started.

## Ownership, release and reuse

Inventory verifies the local endpoint's listener pid, configured executable,
server start time, authority, resident model manifests and runner descendants.
An ownership receipt is written only while our dispatched attempt holds the
Gateway slot, after its completed HTTP call. Ownership binds the authority,
server lifetime, model digest/context and runner identities.

An unknown model, multiple residents, unexpected/orphan runner, unreadable
inventory or stale ownership blocks loading. Nothing foreign is adopted,
signalled or unloaded. On switching, only the previously verified owned resident
receives `keep_alive: 0`. Its absence from `/api/ps` **and** disappearance of its
runner must be observed before loading the target. An uncertain unload
quarantines the dispatched operation; the benchmark boundary pauses instead.
No automatic recovery or service stop is introduced.

The same owned artifact/context may stay resident for consecutive calls. A smaller
incremental memory reservation requires a verified expiry covering the full
operation deadline and margin. Otherwise the full load envelope is reserved,
because idle expiry could turn an apparent warm call into a cold load. Existing
immutable generation settings and bounded keep-alive are not silently changed.

## Memory admission

Pressure percentage is a safety signal, not a byte estimate. `System.memory/0`
adds physical and available bytes using Ollama v0.34.4's Darwin VM-counter formula:
physical minus active, inactive, speculative, wired and compressor pages, plus
purgeable and external/file-backed pages. These categories overlap; do not sum
RSS across processes or add file-backed to inactive memory. The result is a
reclaimable-adjusted estimate, not guaranteed immediately free/no-swap memory.

No model load is admitted without a reviewed plan at
`<models_root>/memory-plans/<config_hash>.json`. This change installs no plan and
changes no live configuration. The plan has these fields:

| Field | Required meaning |
|---|---|
| `version` | `model-memory-plan-v1` |
| `config_hash`, `context_tokens` | Exact immutable configuration and context |
| `load_peak_bytes` | Conservative additional peak for loading and executing, including transient overhead |
| `reuse_increment_bytes` | Positive conservative additional execution requirement for a verified warm lease |
| `basis_kind` | `estimate` or `measurement`; never relabel an estimate |
| `basis_sha256` | Commitment to preserved, reviewable calculation/measurement evidence |

The load envelope cannot be smaller than the pinned model/projector artifact
bytes. Reuse cannot exceed it. Measured byte availability must cover the selected
envelope **plus** the existing minimum-free percentage of physical memory; the
existing free-percent, swap-growth, context, output, deadline and daily guards
remain. Missing, mismatched, malformed or unreadable plans/accounting block.
A plan is an operator-reviewed admission input, not a model-quality qualification
or proof that macOS will never page. Its evidence must be inspected before any
later readiness authorization.

## Durable diagnostic capture

`scripts/phase4/capture_v4.exs` is an opt-in development harness helper. It starts
no model. A separate collector preserves the unchanged permitted decoded first
exchange in an exclusive, fsynced original-term journal before JSON conversion.
It records initial, periodic and final process-tree RSS samples independently of
the final receipt, and retains sampling errors as unavailable rather than zero.
Serialization failure does not kill the caller's cleanup path. The companion
adapter requires captured events, actual samples, normal acceptance and an
available/unheld service before another readiness phase can proceed.

This is decoded-response capture, not a byte-exact HTTP archive. Runtime retention
checks/thinking redaction still apply. Sampled maximum summed process RSS is not
continuous peak, unique unified-memory use, physical footprint or model-only
allocation. Abrupt interruption can still leave an incomplete journal; that is
reported, never repaired into a successful observation. Missing historical raw
responses and peak receipts remain missing.

## Later live check — proposal only

After separate authorization, freeze the library/harness, one installed artifact,
unchanged generation/options/limits and a reviewed memory plan. Inventory and
capture all host/process/model state without touching unrelated workloads. If
byte headroom cannot be verified, make zero model calls. Otherwise allow at most
one first cold synthetic readiness call and one first warm call, with durable
journaling/resource samples and no retries. Stop after any conformance, capture,
release, memory or swap failure. Verify release of only our model under the shared
slot at the end. Do not start a second-model switch probe until this is reviewed;
switching concurrency/failure paths are tested offline here.

Passing that check would verify only bounded execution/memory behavior. Source-
faithfulness development comparison, frozen five-persona qualification and generic
controls on untouched holdouts, evaluator and actual human review, five qualified
immutable bindings and verifier sign-off remain. No promotion, editor activation,
scope reduction or automatic experiment expansion follows.
