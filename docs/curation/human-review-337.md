# Owner review for #337

The private review is separate from the app. It has no endpoint for model
calls, source refresh, publishing, administrative labels or freezing.
The server listens on Studio loopback only. Keep the port private. Anyone
with access to the local forwarded port can submit reviews. It assumes
a single trusted reviewer on this Mac.

## What to check

Open http://127.0.0.1:4605/ on the Mac that owns the SSH tunnel. Each case
covers one word. Check every source against its own proposal. Different
meanings are deliberate. Do not rank the senses. Each card groups five
checks into a single comparison.

1. Does the headword match?
2. Does the proposal preserve the source’s meaning, uncertainty, scope
   and dates? Direct quotations must match exactly. Do not penalize style.
3. Is the credit correct?
4. Is the simulated copy still within its time limit at use?
5. Was it still available at use?

Capture on 12 April and use on 16 April are simulation dates. The withdrawal
and expiry states are fictional. They never authorize actual use of expired
or withdrawn evidence. Check each definition in the packet, then mark every
problematic row and save the flags, or approve all rows if valid. If there are
multiple faults on one row, choose Other problem for adjudication. Defer for
later if uncertain. No blank form is accepted as a review without an action.
Return to any numbered case to amend a review. All revisions are retained.

## What the results mean

There are 400 randomized development packets. All source entries are local,
active dictionary definitions. These are transformed draft probes, not real
model generations. Each word has four to six items. The five mock ballots
exercise five different check dimensions, rotated across fixture slots.
One owner action applies to all visible checks. The five slots do not represent
independent human judgments or persona output. Uncertainty probes use qualified
definitions as proxies. These are not a substitute for human adjudication of
real contested news, paraphrases, attribution or private beliefs.

Do not assert independence from lexical diversity alone. Source records are
disjoint between words, but there are only two dictionary providers and repeated
mutation patterns. Audit clustering and add independently authored cases where
needed. The calibration and qualification sets must stay disjoint from all
these development words.

## Operations

Start in the external Studio checkout with the private test environment from
offline-337.md. The pinned manifest already exists. Never regenerate it over
an active review. Its reproducibility depends on the frozen corpus, ordering,
source eligibility, builder version and runtime. A new corpus needs a new
manifest version, digest and queue.

```sh
umask 077
python3 -B scripts/phase4b/review337.py verify
python3 -B -m unittest discover -s scripts/phase4b -p 'test_*337.py'
# Only if the server is down
python3 -B scripts/phase4b/review337.py serve
```

From the reviewing Mac, if the tunnel is down:

```sh
ssh -NT -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=yes -o HostKeyAlias=holdens-mac-studio -L 127.0.0.1:4605:127.0.0.1:4605 holden@192.168.1.30
```

Use the private STOP-337 switch to pause review. The server also honors
STOP-336. Each GET and save rebuilds the case read-only from the installed
corpus on port 5434 and verifies every source digest. No evidence or proposal
text is stored in the queue. The private manifest contains the answer key.
Keep it out of the web root and away from reviewers. The owner database
stores revision history with case indices, flags and timestamps. Do not
copy the draft key into reviewer decisions.

When all cases have been reviewed, an operator can run
`python3 -B scripts/phase4b/review337.py freeze` on the Studio. This is a
separate explicit action. Verify coverage, eligibility and independent
adjudication first. A conflict with the draft key blocks export. Preserve
the original review, resolve it independently and replace bad fixtures in
a new version. Never change a valid owner judgment to make the numbers pass.
A successful freeze locks the local review and writes private JSONL plus a
SHA-256 printed to the terminal. Only the faulty dimension of each challenge
counts as an unsafe observation. Use score337.py with the frozen labels and
separately obtained blinded predictions. No predictions are created here.

The numerical, provenance and safety gates in #337 and the #320 stop decision
still apply. Finishing the review never authorizes or schedules live calls.
