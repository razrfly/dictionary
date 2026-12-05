# Decoder execution diagnostic v1 — 5 December 2026

This is twelve synthetic first calls, not persona evaluation, source-faithfulness
acceptance or qualification. Preserve all prior results, including the failed
repair at bf38f85. No new semantic comparison is authorized by this protocol.
Required qualification human review remains outstanding; no preliminary ratings
are requested or inferred.

## Prior evidence and timeout distinction

The prior archive retains final messages plus completion/attempt metadata, not
byte-exact full HTTP requests/responses or hidden thinking. Reconstructed messages
match all twenty executed prompt hashes. Original full-wire hashes have not been
reproduced; this gap is disclosed, not treated as verified wire identity.
Nine repaired responses exhausted 1024 generated tokens while emitting malformed,
multiple or appended objects, repeated instructions and commentary. Five current
responses stopped normally but failed sentence completion. Offline use of the pinned tokenizer accounts for 1021–1022 final-content tokens
in each of the nine 1024-token failures. Thus almost all output budget went to
visible continuations, not the input prompt. Small tokenizer-boundary differences
and unretained thinking metadata prevent exact attribution of the last tokens.
There is no evidence that increasing limits would resolve structural correctness.

The private sandbox-owner timeout occurred at 19:37:05.219 UTC on 4 December,
during attempt 8 (19:36:48.603740–19:37:06.438058 UTC). It was not solely a later
verification error. Attempt 1 already exhibited the repaired failure before that
error. All twenty attempts, captures and charges are present, with zero transport
retries. No lost outcome is observed; effects on reconnect/settlement latency
cannot be excluded. These facts do not establish that the timeout caused the
model's malformed token-exhausted responses.

The new private operational runner explicitly uses DBConnection.ConnectionPool,
not SQL Sandbox ownership. Its guard accepts only the exact new private test
database on dictionary's isolated endpoint. This changes neither global test
configuration nor the 120-second inference deadline. A separate no-inference
connection probe must cross the former 120-second owner boundary before live work.

## Fixed model, request and factors

Same installed direct-answer qwen3.5:9b Q4_K_M artifact, weights digest
`dec52a44569a2a25341c4e4d3fee25846eed4f6f0b936278e3a3c900bb99d37c`.
Pin runtime/template/tokenizer and full immutable configuration before call 1.
Generation: num_ctx 8192, num_predict 1024, temperature 0, seed 195,
think false, keep_alive 10m. One global inference slot, original memory/swap
checks, 120-second deadline plus original reservation margin, 30-minute aggregate
UTC-day budget. No model download, activation, prompt tuning or limit increase.

All requests use one neutral deterministic-copy instruction, no persona dossier.
The user message contains an exact expected_response. Copying it is the sole
useful action; there is no subjective editorial choice. Guidance is appended
verbatim using the frozen EvidenceSelection v10/v11 functions. Schema is computed
verbatim using the frozen v10/v11 functions on the same invented candidate.

| Condition | Guidance | Schema |
|---|---|---|
| A | v10 | v10 |
| B | v11 | v10 |
| C | v10 | v11 |
| D | v11 | v11 |

A/B and C/D isolate guidance; A/C and B/D isolate schema. All other request fields
are identical within the same case. The combined A/D contrast is not a one-factor
comparison and cannot establish causality alone.

## Three frozen cases

Each packet has candidate synthetic:c1, allowed meaning synthetic:m1 and span
synthetic:e1. All material is invented. Even the abstention case retains the same
nonempty candidate/schema branches to exercise the pattern-bearing schema.

- S1: exactly one selected choice with those IDs, evidence_ids array, relation
  literal, and exact reason `Synthetic fixture.`
- S2: exactly {"decision":"abstain","selected":[]}; no added reason or fields.
- S3: same selection shape as S1, exact reason `The label is "A" in C:\demo.`
  JSON must correctly escape the quote and backslash. This is a structure/copying
  stress case, not a quotation attributed to any real source.

Orders: S1 A/B/D/C; S2 D/C/A/B; S3 B/A/C/D. These are frozen Gray-cycle rotations;
adjacent cells change one factor. Three blocks cannot perfectly balance four
starting positions; that limitation is disclosed. Generation seed stays 195.

## Exact outcomes and stopping

A cell passes only if the first response is complete, not token-truncated, has
no tool calls or nonempty hidden-thinking field, has normal stop metadata, fits the unchanged byte bound, parses as exactly one JSON object
with no extra content, and equals the case's exact expected object. Object key
order and JSON layout whitespace do not matter. All IDs, arrays, fields, reason
text and decision do matter. Correct abstention is a structural success for S2;
no usefulness or persona score is assigned.

A condition passes only at 3/3 cell passes with complete request/response/charge
accounting, no guard failure and no unresolved execution defect. No majority
vote, repaired prefix, retry or partial response earns a pass. Report the full
four-condition table and all failures. A 3-case pass is a bounded compatibility
observation, not a statistical guarantee or qualification.

Freeze all twelve request bodies, exact expected objects, hashes, native token
checks, config pins, code SHA and these criteria before first dispatch. Capture
the actual dispatched synthetic request and decoded response/completion metadata;
retain final content unchanged, including malformed output. Hidden thinking text
is excluded with presence/byte/hash metadata retained. Disclose that decoded JSON
capture is not a byte-exact HTTP archive.

Admit whole four-cell blocks only with four full reservations remaining; retain
unrun cells if budget/safety prevents them. Charge all admitted attempts and
transport retries. Run each cell once; no semantic retry. Resource, uncertain
transport or admission failure halts further dispatch. Structural refusals remain
observations and do not trigger prompt changes. Restore only captured authorized
workloads and leave inference stopped/editors disabled.

If a condition passes, report exact evidence and propose a separately frozen
source-faithfulness comparison; do not launch it in this diagnostic. If none
passes, stop and recommend a compatible configuration or installed alternative
based on measured host fit. No automatic download or tuning loop. Qualification
remains HOLD until useful, source-faithful outputs and all existing seat, evaluator,
human-review and verifier gates pass. No deployment, merge or editor activation.

## Recorded result — 5 December 2026

The executed revision was `e2a123e68476b98e9c280f36efd7b07f489a427d`.
A pre-inference startup correction removed test-only HTTP/system overrides and
made the manifest JSON-shaped. That setup created zero inference attempts;
all twelve canonical model-input hashes remained unchanged. The retained setup
record is separate from the twelve actual first responses.

The earlier request reconstruction gap was resolved before inference: restoring
JSON key serialization order reproduced all twenty archived predispatch wire
hashes, as well as executed prompt hashes. This is verified reconstruction,
not an original raw HTTP response archive.

| Condition | Exact first-response passes | Verdict |
|---|---|---|
| A — guidance v10 / schema v10 | 3/3 | PASS |
| B — guidance v11 / schema v10 | 3/3 | PASS |
| C — guidance v10 / schema v11 | 2/3 | FAIL |
| D — guidance v11 / schema v11 | 2/3 | FAIL |

Both pattern-bearing conditions failed S3, the quoted/backslash string, with
invalid extra content and `done_reason=length`, 1024 generated tokens. Both
v10-schema conditions returned the exact expected object. S1 and S2 passed in
all conditions. All twelve captured requests match their frozen wire hashes;
all twelve one-factor contrasts changed only the declared field(s).

The failure follows the escaped-string/schema factor in these fixtures under
both guidances. The mechanism inside the native converter/runtime is not proved,
and three synthetic cases do not establish broad compatibility or persona quality.
Literal thinking-style markers in a refused final message are final-channel text;
no returned hidden-thinking content was present. No prefix was rescued.

All twelve attempts were charged (41,780 ms total), with zero transport retries,
zero new owner timeouts and zero measured swap growth. The separate normal-pool
probe succeeded across 130,016 ms with stable backends. Runtime limits stayed
unchanged. All three captured workloads were restored; inference stopped and
editors remained disabled. Exact executable checks passed 3,520 tests and
19 doctests. Source-faithfulness and qualification remain HOLD.

[Permitted invented cases and unchanged first outputs](evidence/phase4-decoder-diagnostic-v1.json)
include objective validation and exact hashes. No machine/account identifiers or
hidden thinking are published. Private operational receipts retain full decoded
responses and model pins; decoded captures are not byte-exact HTTP archives.

Next proposal, not launched: 20 first calls / 10 matched development pairs on
the preserved source-faithful-v2 dataset. Compare existing v10 guidance/schema
with a new immutable evidence contract combining unchanged v11 guidance and
unchanged v10 schema. Hold artifact, dossiers, evidence, decoding and safeguards
fixed; change guidance only. Preserve independent completion, identity, rights
and expiry checks. Freeze before any future calls, assess every proposal as
AI-assisted development feedback, retain failures, require zero critical bad
reasons and useful supported decisions/appropriate abstention. Actual human
review remains reserved for qualification outputs. No promotion or GO here.
