# Private five-seat fixture preview (#338)

This is the bounded implementation under [#300](https://github.com/razrfly/dictionary/issues/300)
and [#336 §12](https://github.com/razrfly/dictionary/issues/336). It exercises a single non-pilot noun in
an isolated test database. It cannot run an arbitrary headword, crawl providers, invoke an installed
model, qualify a roster or publish an edition. The examples, diary excerpt, evidence records and
decisions are authored fixtures. Attribution labels identify invented source cards.

## Open the page

On the Studio, use the external-drive worktree on branch `codex/338-cold-visit`.
No server or schema installation occurs on application startup. The explicit test script
uses a dedicated partition and verifies the cluster and editor state. Do not use this partition
for precommit or any other test suite.

```sh
export MIX_ENV=test MIX_TEST_PARTITION=p338page DD_DATABASE_PORT=5434 DD_NO_OBAN=1
mix ecto.create --quiet
mix ecto.migrate --quiet
mix run scripts/phase338/serve.exs
```

Forward port 4611 from a private workstation via SSH with both ends bound to 127.0.0.1.
Open [serendipity](http://127.0.0.1:4611/serendipity). The browser refreshes while work
is queued. The page has a source inventory, a private edition, a provenance view and
three readings in shuffled order. The blind view conceals identities but cannot prevent
a reader from inferring the plain version by length. Its order is stable for the server process.
The browser has no write or administration endpoints. A local GET can admit this fixture job.
Loopback is not authentication. Use only on trusted machines, never a public reverse proxy.

The Studio stop file is `/Volumes/LLM Models/dictionary/private/STOP-338`.
While present, the reader refuses page requests and the worker checks the stop before
additional calls and acceptance. A cold browser session after restart can reuse the same
verified edition. The fixtures expire 30 days after seeding. An expired packet is withheld.
No private pilot cache, reviewer decisions or live artifact files are read.

## Redacted integration trace

1. The first request provisions the test word and composition under a database lock.
   A test-only allowlist includes the new word. The default application pilot stays unchanged.
   Five source cards are available before the first ballot. Fixture provider arrival times
   are simulated. No real network request is made. Late updates are driven by a test clock.
2. Refresh.visit admits one durable Oban job. The private process drains the manual test
   queue after the request sends a notification. RefreshWorker takes the ordinary claim.
   The fixture handler is compiled only in test builds and requires an explicit installation.
3. Two immutable test configurations serve five persona bindings plus a separate generic
   control. Every seat sees one frozen packet. Seat-specific fixture rules produce explicit
   votes, abstentions and reason codes. The app expands the codes into explanations.
   The existing #337 grader checks all candidates before ranking. No ballot sees peer output.
4. The gateway settled six attempts. The ledger reserved and released 660 simulated ms.
   Five seats cost 94 simulated ms and the independent control cost 12. The combined
   106 ms includes four 7 ms switches. These are test values, unsuitable for capacity planning.
5. The private write rechecks the claim, configuration, packet and source state. It records
   the candidate in the partition-only fixture338 table. The public pointer remains empty.
   The reader rechecks receipt IDs and contents against the gateway before rendering.
6. The definition received five votes. Each of three highlights received four. The raffle
   example received none. A repeat visit and reader restart left one completed job,
   six completed attempts, zero editor activations and zero publication records.

## Verification and limits

[Integration tests](../../test/scripts/preview338_test.exs) exercise concurrent visits,
one successor after the 30-second source window and 60-second cooldown, receipt substitution,
budget deferral across UTC midnight, unsupported evidence, a missing seat, 3/5 rejection,
expiry at the write fence, withdrawal, veto, owner hold, model unavailability and browser privacy.
An interrupted dispatch is simulated by losing the worker after the gateway records dispatch.
An unresolved attempt stays blocked for reconciliation. The test does not restart the entire host.
The ordinary reader restart was checked separately.

Use a different private test partition for verification. A fresh worktree must have the
ignored data link to the installation's pinned source archives.

```sh
export MIX_ENV=test MIX_TEST_PARTITION=p338check DD_DATABASE_PORT=5434 DD_NO_OBAN=1
mix test test/scripts/preview338_test.exs
mix precommit --max-cases 4
```

Generalized visit enrollment, real evidence scheduling, live adapter qualification,
a seven-day unattended trial and release-boundary testing remain outside this fixture.
No changes to the editorial stop, model permissions or production policy are implied.
