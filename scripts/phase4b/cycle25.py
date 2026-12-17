"""One private wakeup. PostgreSQL holds the queue and per-request evidence receipts."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path("/Volumes/LLM Models/dictionary")
PRIVATE = ROOT / "private"
PROJECT = ROOT / "src/phase5-v25"
STOP = PRIVATE / "STOP-V25"
PREP = ["mix", "run", "--no-start", "scripts/phase4b/prepare.exs"]
SQL = ["/Applications/Postgres.app/Contents/Versions/latest/bin/psql",
       "-XAtw", "-v", "ON_ERROR_STOP=1", "-h", "localhost", "-p", "5434",
       "-U", "postgres", "-d", "devils_dictionary_testp4b1prep", "-c"]


def query(statement):
    return subprocess.check_output(SQL + [statement], text=True,
        env=dict(os.environ, PGOPTIONS="-c default_transaction_read_only=on")).strip()


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def wake(dispatch):
    require(Path.cwd().resolve() == PROJECT, "wrong development checkout")
    os.environ.update(MIX_ENV="test", MIX_TEST_PARTITION="p4b1prep",
                      DD_NO_OBAN="1", DD_DATABASE_PORT="5434", ERL_FLAGS="+S 6:6")
    os.environ.pop("PHX_SERVER", None)
    require(not STOP.exists(), "owner hold")
    require(query("select system_identifier from pg_control_system()") ==
            "7693849764459364596", "wrong cluster")
    if not dispatch:
        subprocess.run(PREP + ["--scan-v25"], check=True)
        return
    require(query("select count(*) from pilot_events where panel like 'private-%-4b1-v24' and event='complete'") == "25",
            "waiting for all original panels")
    require(query("select count(*) from pilot_events where panel like 'stage-v24-%' and event='review-pass'") == "2",
            "stage review missing")
    require(query("select count(*) from curation_configurations where editor_enabled_version_id is not null") == "0",
            "editors active")
    require(query("select count(*) from private_v25_jobs where state='failed'") == "0",
            "failed claim needs review")
    # Keep the last four historical control requests separate from new evidence.
    for word in ("mercy", "promise", "distance", "gratitude"):
        if STOP.exists():
            return
        prefix = "control-v25-" + word + "-%"
        if query(f"select count(*) from pilot_events where panel like '{prefix}' and event='complete'") == "1":
            continue
        require(query(f"select count(*) from pilot_events where panel like '{prefix}'") == "0"
                and query(f"select count(*) from inference_attempts where request_key like '{prefix}'") == "0"
                and not any(PRIVATE.glob("pilot-control-v25-" + word + "-*-start.json")),
                "previous control did not settle")
        budget = json.loads(subprocess.check_output([sys.executable, "scripts/phase4b/account.py"]))
        if budget["remaining_ms"] < 155000:
            print("budget deferred")
            return
        subprocess.run(PREP + ["--control", word], check=True)

    words = query("select distinct word from private_v25_jobs order by word").splitlines()
    require(len(words) == 25, "missing pilot inventory")
    if not STOP.exists():
        subprocess.run(["mix", "run", "--no-start", "scripts/phase4b/news.exs"] + words,
                       env=dict(os.environ, MIX_TEST_PARTITION="p5fresh25"), check=True)
    if not STOP.exists():
        subprocess.run(PREP + ["--drain"], check=True)


if __name__ == "__main__":
    require(sys.argv[1:] in (["--scan"], ["--run"]), "specify --scan or --run")
    os.umask(0o077)
    with (PRIVATE / "cycle-v25.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        wake(sys.argv[1] == "--run")
