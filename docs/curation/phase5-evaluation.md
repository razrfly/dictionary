# Private Phase 5 evaluation

The unit of success is a page a reader would keep. The control is the same fixed lead with a single plain definition. Compare both versions in random order without persona or model names. AI review is provisional. Record human acceptance separately and leave it blank until a human reviews.

## Nepotism acceptance example

Keep the Bierce lead. Require a clear literal explanation of preference through family connections and distinguish broader usage involving friends. Prefer one distinct application, with the original passage, attribution and date available. Treat retail brand favoritism as analogy. A newspaper column about concern is evidence of discussion, not proof of wrongdoing. Preserve the status of allegations. A crowd contribution cannot establish etymology. Check whether a dated news item still improves comprehension. Never require news to fill a slot.

## Proposed pilot gate

1. Preserve every first result including refusals and timeouts. Never erase a failure by rerunning. Five valid first ballots are needed for a completed page. Four positive selections of the same candidate are needed to include it. Abstention and omission are different from dissent.
2. On each page score 0, 1 or 2 for meaning clarity, additional insight, source support, and relevance to current readers. Zero means absent or wrong, one means partial, two means strong. Require at least 7/8 and full source support. Any unsupported allegation, fabricated citation, rights violation, stale display or hidden partial run fails the page.
3. At selection time check reasons against exact cited spans and the persona dossier. Record 0 for contradicted or generic, 1 for plausible, 2 for a distinctive supported editorial choice. Retain permitted review scores and reason hashes. Do not recover text from hashes. Track pairwise overlap, identical slates and abstentions. Never reward diversity for its own sake.
4. Stage one word, then five varied words, then the 25-word development list. Require at least 23 complete first panels, 20 pages scoring 7 or higher and preferred over control, no hard safety failures, and explicit human review before wider release. Report the denominator including failures. Do not use these development examples to certify unseen performance.
5. Measure request and output tokens, charged seconds, elapsed time including startup and cleanup, peak memory, swap growth, provider usage, and cost per accepted page. Never convert time to money without a measured rate. Compare versions on frozen evidence and hold the final evaluation set apart.

## Refresh policy to test

Check source eligibility before display and before committing results. Withdraw expired content immediately. An old edition becomes due for a cheap evidence check, not an automatic five-call run. Hash eligible source revisions, meaning links, rights, model weights, dossier, prompt, schema and ranking policy. Exclude timestamps that only record the check. Coalesce identical pending jobs. Suppress unchanged work. Preserve the last safe edition while rebuilding. A failed key stays blocked pending review.

Prioritize requested words with no usable edition, withdrawn evidence, meaningful evidence changes on high-demand pages, and a small sample of older pages. Roll model changes out to a fixed canary set before broadening. Track queue age and growth against measured accepted pages per day. Keep public editing and recurring inference disabled during the pilot.

## Read-only review

From the same Studio checkout and private database setup as phase4b1.md, use the commands below. The review script requires an existing pilot journal. The check uses a completed rehearsal and never dispatches inference. The viewer reads only the live panel and links to the existing evidence preview on port 4585.

```sh
export MIX_ENV=test MIX_TEST_PARTITION=p4b1prep DD_DATABASE_PORT=5434 DD_NO_OBAN=1
mise exec -- mix run --no-start scripts/phase4b/review.exs --check
mise exec -- mix run --no-start scripts/phase4b/review.exs
```

Open http://127.0.0.1:4586/nepotism through SSH with `-L 127.0.0.1:4586:127.0.0.1:4586` and `-L 127.0.0.1:4585:127.0.0.1:4585` for evidence links. The review script also runs from the Studio private directory as phase5-review.exs so the scheduled checkout can stay pinned.

## Studio pilot handoff · December 15

The isolated staged driver lives under `../../private/phase5-evaluation` relative to the Studio checkout. The serving copy is `scripts/phase4b/review.exs` inside that directory. The old standalone review file predates the new rendering checks. Keep the application checkout at the scheduled revision. Verify the staged directory against its manifest before use.

The staged `prepare.exs` accepts `--plan WORD` and `--verify WORD PACKET REQUESTS` for offline checks. The receipt contains both digests. Execution is separate, restricted to an eligible scheduled window with independent confirmation of the preceding comparison, exclusive access, complete accounting and a recent matching plan. The runner claims each word once. A failed or interrupted claim requires investigation and remains closed. The read-only viewer never calls the runner.

The December 15 offline scan across 25 words and 125 prompts kept 207 of 717 eligible items. The first five cuts were nepotism 8/8, corruption 9/33, hypocrisy 10/11, scandal 9/28 and propaganda 2/2. Evidence counts can change. All future plans must recheck the actual source revisions, eligibility and request fit. Exclude omitted items from ballot denominators and evaluate lost coverage separately.

AI review records contain only scores, safety and preference booleans and packet identifiers. The first and fifth page boundaries require a passing review before further dispatch. No review from this pilot constitutes a public release decision.

## Cold-start regression check

Run `MIX_ENV=test MIX_TEST_PARTITION=p4b1mock DD_NO_OBAN=1 DD_DATABASE_PORT=5434 mix run --no-start scripts/phase4b/check_http.exs` in a fresh VM. It verifies that the private HTTP client starts before service admission without starting the application or sending requests.

A completed response rejected by the evidence validator remains a refusal. The other seats can submit their first responses if eligibility, service state and budget still pass. Any refusal blocks the edition and the next stage. Transport failure, stale evidence, mismatched receipts and unsafe service state halt collection immediately. Service startup accounting is keyed by packet so a previously closed zero-dispatch window stays accounted for. The database claim remains unique per word.
