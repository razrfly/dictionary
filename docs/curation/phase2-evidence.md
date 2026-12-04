# Phase 2 substantive evidence: first implementation slice

Status: isolated implementation, not deployed; Phase 2 has not passed its exit gate.
Baseline: `ed22b6067a6c6f644ea106726e876e42b6dacf80`. Contracts: #318 §11, #320 Phase 2.

## One word through the path

1. Explicit `Sources.CrowdEvidence.fetch(term, lexeme_ids)` performs one bounded
   Urban Dictionary lookup. Exact headword, existing page lexemes, contributor,
   definition identifier and provider permalink are required. No visit hook,
   browser forwarding, inference, new dictionary senses or publication occurs.
2. Only the first matching individual definition's exact first 600 graphemes,
   attribution, dates and references become a revision of an existing source
   record. This is the owner's recorded bounded use, not an assertion of an
   open licence. Existing browser transport is unchanged. Urban Dictionary
   is preferred; Wiktionary evidence remains in the same inventory.
3. `Candidates.evidence_for_page(page, now: now)` reads existing Candidates,
   ShelfCitations and exact revisions. Definitions and quotations carry actual
   text, not rewritten summaries. Commons now retains the provider description
   (existing HTML-to-text extraction), separately from its title. Paths/offsets
   refer to that stored normalized revision, not offsets in the original HTML.
4. The materials page renders this same inventory: passages, attribution,
   separate publication/observation/expiry dates, original source, meaning,
   evidence references, provider gaps and packet omissions. It caches the
   projection with the loaded page and refreshes on source updates, avoiding
   database queries while rendering a drawer patch. The existing complete
   records remain available beyond the bounded projection. The evidence-only
   Candidate projection does not re-enumerate metadata-only catalog works,
   exemplars or claim labels that cannot supply spans. It records that catalog
   exclusion as a source status; the complete records view still offers them.
   This avoids a redundant expensive catalog join during materials loading.
5. `Packet.evidence_for_page(page, now: now)` is an opt-in extension, delegating
   to `Runtime.EvidencePacket`. It preserves historical packet versions and
   does not wire the new version into live dispatch. All models must receive
   one common deterministic cut. At most 24 candidates, 12 meanings, two spans
   per candidate and 600 graphemes per span. Category reservations prevent
   abundant definitions from evicting every quotation/news/visual passage.
   Context cut v2 removes surplus candidates from the most populous category,
   keeping at least one of every category present before context fitting. It
   returns an explicit insufficient-context result if that minimum mix cannot
   fit every arm; it never silently accepts a text-only fit by removing visuals
   or news. Source priority is retained within a category.
6. Context fitting is **not measured** unless the caller supplies fit functions
   for every arm using its complete serialized request and real token budget.
   No estimates authorize inference. The new builder has no inference calls.
7. `Evidence.verify(envelope, payload)` checks exact locators and hashes;
   `EvidencePacket.verify(frozen, fresh_inventory, now)` fences revision,
   restriction and expiry changes before use. Manifests exclude span text.

Source material is quoted JSON user data under a fixed system instruction. It
cannot create roles, tool calls, seats or publication rules. This structural
boundary is tested; resistance by an actual model and semantic grounding are
not established by string/JSON tests.

## Explicit gaps, not successful empty responses

- Missing/disabled/not-loaded sources and rejected candidate observations remain
  visible. Title-only news and visual records have no substantive spans and
  cannot silently become model evidence.
- Existing provider policy remains authoritative. Corpus definitions/quotes
  and licence-qualified Commons descriptions have bounded input paths.
  Description-text licensing is distinct from media-file licensing; see
  [Commons text policy](https://commons.wikimedia.org/wiki/Commons:Licensing#Text_(structured_data,_descriptions,_etc.)). Unknown
  provider model use stays excluded; Guardian's substantive attestation adapter
  is supported structurally but its live input eligibility is not widened here.
- Crowd evidence is word-level usage, not proof it expresses every installed
  sense. It does not create permanent identity claims or change #217 C1.
- Urban Dictionary's 24-hour expiry controls eligibility. This slice does not
  implement payload erasure/retention cleanup, cross-node retrieval admission,
  budget/backoff/coalescing or an automatic provider job. Do not enable the
  explicit fetch API as an automatic visit path until those controls exist.
- Broader cohort fixtures are synthetic routing/shape tests, not live semantic
  acceptance. A live mixed packet, richer news eligibility, on-visit identifier
  resolution, #313 typed event minting and held-concept classification, and
  source-view acceptance across the cohort remain Phase 2 work.
- No five-seat ballot, consensus or publication integration is claimed here.

## Preserved operational obligations

The owner-approved manual nepotism and justice fairness links are exceptions;
see #217's [cross-reference](https://github.com/razrfly/dictionary/issues/217#issuecomment-7410416940)
and the Phase 1 report. Automatic resolution stays identifier-only. Reviewed
WordNet/OEWN bridges retain their namespace caveat.

Phase 1 demonstrated only the documented reduced-contention inference window.
Autonomous operation needs enforceable reservation/admission/isolation; it must
not depend on an operator manually stopping other workloads. No inference is
needed to develop this slice. Editors remain disabled.

The full Phase 0 backup predates the identity repairs. Evidence receipts are not
a fresh full backup. Take a new quiet backup before destructive deployment or
migration. Isolated restoration remains Phase 6. This slice runs migrations only
in its private test partition, never the working database.

## Verification

The new acceptance fixtures exercise the complete mocked retrieval → exact
revision → materials → packet → source path, both crowd sources, all twelve
reconciled word targets, substantive news/visual/quotation text, two-span and
Unicode bounds, missing/expired/restricted/wrong-sense evidence, changed source
fences, one common multi-arm context cut, provider gaps, and instruction-like
source text. A request failure writes no source record. A repeat identical
observation at the same timestamp adds no revision. LiveView regressions and
full precommit checks must pass before this branch is reviewed.
