"""Read-only, fail-closed Studio accounting before starting a pilot service."""
import datetime
import json
import os
import pathlib
import subprocess

ROOT = pathlib.Path("/Volumes/LLM Models/dictionary/private")
LLAMA = ROOT / "phase4-citations-v19-dev"


def query(database, sql):
    return subprocess.check_output(
        ["/Applications/Postgres.app/Contents/Versions/latest/bin/psql", "-XAtw", "-v", "ON_ERROR_STOP=1", "-h", "localhost",
         "-p", "5434", "-U", "postgres", "-d", database, "-c", sql],
        env=dict(os.environ, PGOPTIONS="-c default_transaction_read_only=on"),
        text=True, timeout=10).strip()


def account():
    day = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    databases = query("postgres", """SELECT datname FROM pg_database
        WHERE datallowconn AND datconnlimit <> -2 AND datname LIKE 'devils_dictionary%'""").splitlines()
    charges = {}
    for db in databases:
        if not query(db, "SELECT to_regclass('public.inference_attempts')"):
            continue
        row = query(db, f"""SELECT (SELECT count(*) FROM inference_attempts
            WHERE state IN ('admitted','dispatched','uncertain')),
            coalesce(sum(amount_ms) FILTER(WHERE kind='charge' AND day='{day}'),0),
            coalesce(sum(CASE kind WHEN 'reserve' THEN amount_ms WHEN 'release' THEN -amount_ms ELSE 0 END),0)
            FROM inference_ledger_entries""")
        active, charged, reserved = map(int, row.split('|'))
        if active or reserved or charged < 0:
            raise RuntimeError("unsettled service or reservation")
        charges[db] = charged
    if not {'devils_dictionary_testp4v19live', 'devils_dictionary_testp4b1prep'} <= charges.keys():
        raise RuntimeError("missing accounting database")
    ledger = sum(charges.values())
    result = dict(day=day, ledger_ms=ledger, databases=len(charges))
    if day < "2026-12-16" or not (LLAMA / "today-accounting.json").is_file():
        return dict(result, blocked="scheduled comparison not settled")
    def read(name):
        return json.loads((LLAMA / name).read_text())
    actual = read("today-accounting.json")
    if (read("execution-result.json")["status"] != "development_executed"
            or actual["calls"] != 2 or (LLAMA / "safety-halt.json").exists()
            or read("live-stop-confirmation.json")["tuple"][0] != "ok"):
        raise RuntimeError("unverified comparison completion")
    prior = read("prior-budget.json")
    overhead = 0
    if day == prior["day"]:
        if actual["charged_ms"] != charges['devils_dictionary_testp4v19live']:
            raise RuntimeError("comparison ledger mismatch")
        overhead = (max(0, actual["prior_included_ms"] - prior["total_charged_ms"])
                    + max(0, actual["wall_ms"] - actual["charged_ms"]))
    for latch in ROOT.glob("pilot-*-start.json"):
        if json.loads(latch.read_text())["day"] != day:
            continue
        done = latch.with_name(latch.name.replace("-start.json","-end.json"))
        if not done.exists():
            raise RuntimeError("unreconciled pilot start")
        costs = json.loads(done.read_text())
        if not costs["stopped"]:
            raise RuntimeError("pilot cleanup unresolved")
        overhead += max(0, costs["wall_ms"] - costs["charged_ms"])
    return dict(result, overhead_ms=overhead,
                remaining_ms=max(0,1800000 - ledger - overhead - 300000))


if __name__ == "__main__":
    print(json.dumps(account()))
