# Private reading room · #336

The Studio serves the review pages separately from the Phoenix application. There are no public routes, publishing controls, model requests or provider refreshes. The server reads three PostgreSQL databases in read-only mode on port 5434. Only run it on a trusted single-owner machine. Anyone with local loopback access can read and rate. Do not share the tunnel or proxy it.

## Open

On the owner's Mac, if the tunnel is down, run

```sh
ssh -NT -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=yes -o HostKeyAlias=holdens-mac-studio -o BatchMode=yes -L 127.0.0.1:4596:127.0.0.1:4596 holden@192.168.1.30
```

Open [the scoreboard](http://127.0.0.1:4596/pilot), [enriched nepotism](http://127.0.0.1:4596/pilot/on/nepotism) or [historical nepotism](http://127.0.0.1:4596/pilot/history/nepotism). Use the numeric address and this exact port. The origin and host guards reject alternatives.

## Restart the server

Run from the Studio integration checkout with the browser branch checked out. Leave the V25 worker checkout alone.

```sh
cd "/Volumes/LLM Models/dictionary/src/phase5a-335"
export PATH="$HOME/.local/share/mise/shims:/opt/homebrew/bin:/Applications/Postgres.app/Contents/Versions/latest/bin:$HOME/.local/bin:$PATH"
export MIX_ENV=test MIX_TEST_PARTITION=p4b1prep DD_NO_OBAN=1 DD_DATABASE_PORT=5434 ERL_FLAGS="+S 6:6"
unset PHX_SERVER
umask 077
mix run --no-start scripts/phase4b/browser.exs --check
mix run --no-start scripts/phase4b/browser.exs
```

The check reconstructs views and prints aggregate counts without passages. The server stays in the foreground. Stop it with Ctrl+C. Never run tests in the receipt partition. Use a separate shell with `MIX_ENV=test MIX_TEST_PARTITION=p336mock DD_NO_OBAN=1 DD_DATABASE_PORT=5434` for precommit.

## Interpret the results

- The scoreboard follows the current V25 job for each of the 25 development words. A star marks the #336 cohort. Pending rows link only to V24. Costs are charged milliseconds converted to seconds. V24 controls were run separately on matched packet hashes.
- The journal retains decisions, structured labels and evidence IDs. Original free-text reasons cannot be recovered from hashes. Generic votes are separate. A completed job can have zero highlights.
- Intact comparisons must reproduce the result with eligible material. A partial archive shows historical choices and only current WordNet or Wiktionary revisions matching the original evidence IDs and meanings. The lead is current and outside the vote. The plain control is the first available shortlisted definition. The generic control is the recorded independent choice.
- Reload to recheck withdrawal. Time-limited items trigger a page refresh before expiry. Closing the tab clears the view. Never copy or cache source excerpts.
- Human ratings go to a private, append-only directory at `../../private/owner-ratings-336`. Files contain only identifiers, version, timestamps, choices and scores. The scoreboard uses the latest review for each run. Partial observations never count toward the intact preference summary. These development ratings do not qualify seats or replace a new #336 evaluation.
