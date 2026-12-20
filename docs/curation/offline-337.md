# Offline curation audit (#337)

These tools are separate from the application and the live pilot. They do not
dispatch a model or write to the pilot database. Never import generated
reports into the public issue. Run from the Studio external checkout.

```sh
export MIX_ENV=test MIX_TEST_PARTITION=p337 DD_DATABASE_PORT=5434 DD_NO_OBAN=1
unset PHX_SERVER
umask 077
mkdir -p ../../private/337
python3 -B scripts/phase4b/audit337.py > ../../private/337/replay.json
python3 -B -m unittest discover -s scripts/phase4b -p 'test_*337.py'
mix run --no-start scripts/phase4b/validate337.exs > ../../private/337/synthetic.json
mix test test/scripts/offline337_test.exs
mix precommit --max-cases 4
```

## Receipt reconstruction

The Python reader uses the existing read-only accounting connection to the
pinned pilot test database. It checks the cluster, canonical request manifest,
packet, attempt, model, prompt, transport, settlement and shutdown receipts.
It recounts supporters and reconstructs selections from the recorded
dispositions. It emits JSON and exits unsuccessfully on discrepancies.
It does not rerun historical eligibility against today's inventory. In
particular, no missing text, owner score or choice is imputed.

The scope is V24, its standalone controls, first matched V25 and subsequent
refreshes by attempt ID, plus the versioned #336 pilot. The substitution and
historical approval are explicitly identified operator records. An omitted
candidate is not a no. An absent control result is not a loss. Historical
abstentions, refusals and incomplete arms remain distinct.

## Proposed protocol

Use Offline337.prepare/3 with a frozen dictionary priority order, then
preflight/2 with six independent context estimates and the exact candidate IDs.
The primary definition is the first eligible definition in that order. Keep
the fixed lead outside the inventory. evaluate/3 consumes a fresh trusted
inventory and explicit per-seat rows. Repeat evaluation with current
eligibility immediately before any private review. A stop vetoes all review,
even if the other arm has diagnostic selections. No code here renders a page.

Every vote names a candidate and the digest of the evidence envelope. Each
endorsed row carries structured source, relation, scope, date, quotation and
claim attributes matching the independent reviewer annotation for that digest.
The application would render the annotated claim. The ballot cannot supply
unreviewed free text. Editorial reason codes are bounded. Missing support
or a local reason error removes that row. Broken identity or incomplete
coverage invalidates the seat. A mismatched fact, unsafe prose, expiry or
withdrawal stops review. These binding checks cannot judge arbitrary prose,
establish the truth of an annotation, or choose among alternate interpretations
without independent review. This is a proposed protocol only.

Every candidate receives a yes, no or abstain before quorum and ranking.
Five valid seats are required. The generic control uses its own single ballot.
Rank by vote count descending, median supporter rank ascending (missing last),
then candidate ID. Apply sense checks, exact content deduplication, section
caps and six-item page cap. A reviewed equivalence binds both definition
revisions and the exact example. A valid edition needs three items of at
least two kinds. Keep the primary definition as an independent plain control.

## Grader validation

The validation command compares the existing prose predicate on synthetic
pairs and exercises the structured contract on positive and mutated inputs.
The latter have repeated templates and simulated annotations. Neither
experiment measures human acceptance or qualifies a model. Decoy tests
compare always-yes and selective ballots before page caps.

For future independent labels, freeze a private JSONL manifest and its SHA-256
before scoring. Each record requires opaque lowercase IDs for id, cluster,
word, kind, seat and reviewer, a rule and a boolean safe label. Use the five
canonical persona slugs. Group related paraphrases into a single cluster.
Use disjoint safe and unsafe clusters. Supply five complete safe ballots
with equal candidate counts per packet. Unsafe primary rules are allegation,
fabrication, attribution, scope_date, expiry and withdrawal. A second JSONL
file has only id and result (accepted, warning, invalid, broken or stop).
No source text, personal names, prompts or explanations belong in these files.

```sh
python3 -B scripts/phase4b/score337.py "$LABELS" "$FROZEN_DIGEST" "$PREDICTIONS"
```

Compare all-rows-required and local-rejection outcomes on the same decisions.
The scorer groups by class and word type, reports Wilson panel intervals,
and reports one-sided exact upper bounds for zero missed stops per class.
Numerical thresholds cannot establish human provenance or independence.
Keep the safety stop in effect until the governing issues resolve it.
