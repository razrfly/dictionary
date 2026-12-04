# Phase 2 evidence foundation

This implementation is isolated and is not deployed. It does not activate
editors, inference, five-persona voting or publication. Acceptance is recorded
against an exact head on #320; earlier failed receipts remain preserved.
Contracts: #318 §11, #320 Phase 2, #217 and #313.

## Shared source path

`Candidates.evidence_for_page/2` projects existing sense/content revisions,
ShelfCitations and individual crowd SourceRecord revisions. No second source
store is introduced. Every envelope includes intended word/sense identities,
revision and observation references, source URL, attribution, distinct dates,
expiry and exact located/hash-checked spans. Two spans of 600 Unicode graphemes
per candidate are the maximum. No title is substituted for missing text.
Commons explicitly requests ImageDescription; its normalized source description
is distinct from the file title and from media licensing.

The materials view reads the same inventory and status function as the packet.
It preserves broader displayable records, shows source failures/cooldowns,
expiry and packet-limit omissions, and distinguishes word-level usage from a
particular sense. Its bounded preview is explicitly not a measured dispatch.
The projection is cached on page/source changes, with an expiry timer; opening
plain disclosures does not rebuild the inventory or retrieve providers.

## Bounded retrieval and retention

A connected eligible page admits background identity and crowd jobs outside
first paint. Canonical sorted lexeme IDs, database advisory locks, a unique
source/scope key and generation/lease fences coalesce concurrent visits. The
private read-only preview suppresses admission. Source kill switches are checked
before retrieval and again before commit. The admission queue is capped at 100;
running leases are 60 seconds. Queued Oban generations remain coalesced through
queue delays, and the cap counts actual outstanding jobs. Identity retrieval is at most five published QIDs in one
request, with no parent walk, title search or inferred/manual fallback.

On-visit materialization takes the complete identity lock set before source
upserts. Newly discovered lock contention rolls the fenced transaction back and
records an explicit identity_busy deferral; it does not retry HTTP inline.

The new request ledger shares source budget and pacing with discovery and
quotation verification. Every attempted HTTP call is charged, identity/crowd
transport has no hidden retries, and future visits observe explicit cooldowns:
identity success/empty 48 hours, crowd success 24 hours, empty crowd 30 minutes,
failed/deferred retrieval at least 60 seconds. Provider-level backoff remains
binding. HTTP bodies are byte-capped; crowd retrieval retains one matching
individual definition, never its full response. Current receipts record failures
as failures, not successful empty responses.

Urban Dictionary and Wiktionary both remain available, with individual Urban
Dictionary definitions preferred. Their author, definition ID, permalink and
observation dates are retained. The existing 24-hour crowd validity now has
physical redaction as well as eligibility expiry: scheduled expiry jobs and the
existing maintenance sweep redact passage text from all due historical revisions.
Attribution, hashes, dates and audit references may survive. Backup projection
redacts crowd passage payloads even before expiry; restoring a bundle cannot
silently reactivate them. No production cleanup was performed for acceptance.

Guardian remains the owner's approved bounded news-feed use: attributed native
passages and original article links, recorded as owner-directed feed excerpts.
This does not assert an open licence or provider permission. Existing native
provider retention and backup redaction stay binding. Other providers' input
policies are unchanged; unavailable or unsupported material remains excluded.

## Packet and context checks

`Runtime.EvidencePacket` remains opt-in and does not replace historical runtime
packets. One deterministic common cut is used for every compared model. The
24-candidate and 12-meaning limits reserve the available category mix; the
existing context-cut v2 removes surplus, preserving at least one candidate per
represented category. An impossible minimum mix returns an explicit refusal.
All exclusions are recorded. Reordered input cannot change the cut.

`Runtime.ContextChecks.prepare/3` uses `Ollama.request_body/3`, the same envelope
as dispatch. The offline Python driver checks installed GGUF artifact/vocabulary,
BPE merges and native template pins; tokenizes the full serialized request and
the rendered prompt; reserves the configured output budget; and refuses an
absent or unsupported tokenizer. The conservative charge is the larger of the
two input counts. The real baseline and comparison use the same common packet.
GGUF QWEN35 byte splitting is verified against the runtime-pinned
[llama.cpp b11081 implementation](https://github.com/ggml-org/llama.cpp/blob/b11081/src/llama-vocab.cpp).
HF NFC normalization is disabled to match that byte-preserving path. Native
wrapper parity follows the exact
[Ollama v0.34.4 renderer](https://github.com/ollama/ollama/blob/v0.34.4/model/renderers/qwen35.go).
Tokenizer package versions are pinned in the private asset manifest.
No model is loaded. A changed artifact, template, wrapper, topology, schema or
budget requires measurement again. The helper is deliberately limited to the
verified QWEN35 text-only system/user topology, not a generic tokenizer claim.

`Evidence.verify/2` checks source locators and exact span hashes;
`EvidencePacket.verify/3` checks the frozen packet against a fresh inventory,
including restrictions, revisions and expiry before use. Manifests and token
receipts contain hashes/references and counts, not copied passage text.

`EvidenceSelection` validates bounded evidence-linked selections and labels
editorial analogies as interpretations. Reported events retain attribution;
unknown IDs, wrong meanings, duplicate choices and stale packets are refused.
Provider text is untrusted JSON user data under a fixed instruction; native role
delimiters are escaped. These are structural checks, not proof of actual model
reasoning, persona quality or factual correctness. Later phases own those tests
and the complete five-seat binding/ballot/consensus/publication integration.

## Retained work and operating obligations

The three-row farce manifest and source-typed event/work/artifact repair are
reconciled with retained draft #313; see [typing policy](phase2-event-typing.md).
No production nominations or reviews were written. #304 remains Phase 6 work.

Approved manual nepotism and justice fairness mappings remain exceptions under
[#217](https://github.com/razrfly/dictionary/issues/217#issuecomment-7410416940),
not an automatic matching rule. Reviewed WordNet/OEWN namespace bridges keep
their caveat. The full backfill is deferred; development examples are not unseen
model-evaluation holdouts.

Phase 1's reduced-contention inference envelope remains binding. Autonomous
operation needs enforceable resource admission/isolation. The full backup
predates identity repairs: take a fresh quiet backup before destructive deployment
or migration. Isolated restore rehearsal remains Phase 6. This implementation
migrates only its private test/acceptance databases and does not change the
working configuration, database, serving revision or editor enablement.
