"""Bounded private #336 cohort. One wake, never retry a claimed seat."""
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from account import ROOT, account, query

BASE = ROOT / "336-v8"
DB = "devils_dictionary_testp4b1prep"
STAGE2 = ("hypocrisy", "scandal", "ambition")
STAGE3 = ("vanity", "greed", "envy", "cowardice", "fame", "celebrity", "privilege", "truth", "justice", "freedom")
RESERVE = ("influence", "fashion", "morality", "wisdom")


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def verify(head):
    require(not any((ROOT / s).exists() for s in ("STOP-336", "STOP-V25")), "hold")
    require((BASE / "approved-stage2").is_file(), "missing approval")
    require(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == head, "revision changed")
    require(not subprocess.check_output(["git", "status", "--porcelain", "--untracked-files=no"]), "checkout changed")
    require(query(DB, "select system_identifier from pg_control_system()") == "7693849764459364596", "cluster")
    require(query(DB, "select count(*) from curation_configurations where editor_enabled_version_id is not null") == "0", "editor enabled")


def mix(script, *args, fresh=False):
    return subprocess.check_output(["mix", "run", "--no-start", "scripts/phase4b/" + script, *args],
        env=dict(os.environ, MIX_TEST_PARTITION="p336fresh" if fresh else "p4b1prep"),
        text=True)


def run(word, head, fresh):
    verify(head)
    key = "private-336-" + word + "-v8"
    start = ROOT / ("pilot-" + key + "-start.json")
    end = ROOT / ("pilot-" + key + "-end.json")
    require(not start.exists() and not end.exists(), "preserve existing run " + word)
    require(query(DB, f"select count(*) from pilot_events where panel='{key}'") == "0", "existing claim")
    budget = account()
    require(budget["remaining_ms"] >= 340000, "defer to next UTC budget")
    if fresh:
        result = mix("news.exs", word, fresh=True)
        require("succeeded" in result or "cached" in result, "source refresh failed " + word)
    check = mix("prepare.exs", "--compact336-v8-check", word)
    print(check.strip(), flush=True)
    if check.strip().endswith("THIN"):
        return False
    require(check.strip().endswith("READY"), "preflight")
    sock = ROOT / ("336-v8-" + word) / "reasons.sock"
    require(not sock.exists(), "existing cache")
    cache = subprocess.Popen(["mix","run","--no-start","scripts/phase4b/browser.exs","--v8-cache",word],
        stdin=subprocess.DEVNULL, start_new_session=True)
    for _ in range(120):
        require(cache.poll() is None, "cache exited")
        if sock.is_socket():
            break
        time.sleep(0.25)
    require(sock.is_socket(), "cache unavailable")
    verify(head)
    result = mix("prepare.exs", "--compact336-v8-run", word)
    print(result, flush=True)
    require(json.loads(end.read_text())["stopped"], "shutdown")
    require(query(DB, f"""select count(*) from inference_attempts a
        where split_part(a.request_key,':',1)='{key}' and state='completed'
        and exists(select 1 from inference_ledger_entries l where l.attempt_id=a.id and l.kind='charge')""") == "6", "incomplete ledger")
    require(":verified" in result or ":refused" in result, "unverified result")
    return True


def main():
    os.umask(0o077)
    require(os.environ["MIX_ENV"] == "test" and os.environ["MIX_TEST_PARTITION"] == "p4b1prep"
            and os.environ["DD_DATABASE_PORT"] == "5434" and os.environ["DD_NO_OBAN"] == "1"
            and not os.getenv("PHX_SERVER"), "private test only")
    stage, head = sys.argv[1:]
    require(stage in ("stage2", "stage3"), "stage")
    lock = (BASE / "batch.lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    verify(head)
    if stage == "stage2":
        wake = dt.datetime(2026,12,20,0,1,tzinfo=dt.timezone.utc)
        print("Stage 2 waiting until", wake.isoformat(), head, flush=True)
        while True:
            delay = wake.timestamp() - time.time()
            if delay <= 0:
                break
            time.sleep(min(delay, 60))
        require(time.time() < wake.timestamp() + 3600, "wake missed")
        words = STAGE2
    else:
        require((BASE / "verified-stage3").read_text().strip() == head, "missing editorial review")
        words = STAGE3
    reserves = iter(RESERVE)
    for word in words:
        while not run(word, head, stage == "stage3" or word in RESERVE):
            print("thin evidence", word, flush=True)
            word = next(reserves)
    print(stage, "settled", account(), flush=True)


if __name__ == "__main__":
    main()

