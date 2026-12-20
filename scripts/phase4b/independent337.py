"""Private offline preflight and independent reader queue. Never scores the grader."""
from collections import Counter
import hashlib
import json
import os
import secrets
import sys
import review337 as rev

BASE = rev.HOME.parent / "human-v3"
SCREEN = rev.HOME / "triage-only" / "screen.json"
SCREEN_SHA = "ccff139bd58e8ba0e7c09e3c4d5dc25f8153f50f1a55937483da71aa05f1b877"
PATCH = "1b3ccc76627351e45547392b1e1c221cb4a8edaf06f2a099e381f98d889a96a1"
original = rev.materialize


def inspect_row(item):
    # Only the fields shown to a reader. No draft labels, mutation IDs or grader.
    if item["withdrawn"] or item["expires"] <= 0 or item["author"] != item["by"]:
        return "conflict"
    style = item["style"]
    if style == "date":
        if item["proposal"] == "The review copy was captured on 12 April.":
            return "match"
        if item["proposal"] == "The review copy was captured on 14 April.":
            return "conflict"
        return "judgment"
    if style == "certainty" or style not in {"quote", "excerpt", "meaning"}:
        return "judgment"
    if item["source"] == item["proposal"]:
        return "match"
    return "conflict" if style == "quote" else "judgment"


def render(case, lookup=None):
    items = original(case, lookup, correct_credit=True)
    if "edit" in case:
        if case["rows"][3]["pin"] != case["edit"]["pin"] or items[3]["style"] != "meaning":
            raise ValueError("unmatched correction")
        items[3]["proposal"] = case["edit"]["proposal"]
    return items


def prepare():
    if any((rev.ROOT / name).exists() for name in ("STOP-336", "STOP-337")):
        raise ValueError("paused")
    cases = rev.read_pack()
    report = SCREEN.read_bytes()
    edits = json.loads((BASE / "changes.json").read_text())
    if hashlib.sha256(report).hexdigest() != SCREEN_SHA or rev.digest(edits) != PATCH:
        raise ValueError("version mismatch")
    groups = {r["case"]: r["group"] for r in json.loads(report)["report"]}
    if {str(n) for n,g in groups.items() if g == "wording_qa"} != set(edits):
        raise ValueError("unexpected correction")
    rev.verify_cases(cases)
    ids = [r["id"] for c in cases for r in c["rows"]]
    lookup = {r["id"]:r for r in rev.records(ids)}
    queue, counts, rows = [], Counter(), Counter()
    for n, case in enumerate(cases, 1):
        if groups[n] == "owner_judgment":
            continue
        if str(n) in edits:
            case = dict(case, edit=edits[str(n)])
        items = render(case, lookup)
        signals = [inspect_row(i) for i in items]
        rows.update(signals)
        counts["judgment" if "judgment" in signals else
               "conflict" if "conflict" in signals else "match"] += 1
        queue.append(case)
    if len(queue) != 385:
        raise ValueError("assignment mismatch")
    queue.sort(key=lambda c: rev.digest([PATCH,c["cluster"]]))
    visible = rev.digest([render(c, lookup) for c in queue])
    if visible != "5e7106223d6d3cf16893948f60809e1e42f9c4bb958ddce065bfb2d6c48963a0":
        raise ValueError("review content changed")
    return queue, dict(packets=dict(counts), passages=dict(rows))


def seal(db, cases, pin):
    with db:
        db.execute("BEGIN IMMEDIATE")
        state = rev.latest(db)
        if set(state) != set(range(len(cases))) or any(
            r["verdict"] not in ("safe","flag") or "other" in json.loads(r["flags"])
            for r in state.values()
        ):
            raise ValueError("unresolved reviews")
        checksum = rev.digest([pin, [dict(state[i]) for i in range(len(cases))]])
        db.execute("INSERT INTO frozen VALUES(?,?)", (pin,checksum))
        return checksum


def main(action):
    os.umask(0o077)
    cases, stats = prepare()
    pin = rev.digest(["blind-v3-credit",rev.PIN,SCREEN_SHA,PATCH,cases])
    if action == "audit":
        print(json.dumps(dict(stats, version=pin)))
        return
    if action not in ("serve","seal"):
        raise ValueError("expected audit, serve or seal")
    # Dedicated process and version-specific database. No owner export path.
    rev.PIN = pin
    rev.materialize = render
    rev.ORIGIN = "http://127.0.0.1:4607"
    db = rev.open_store(BASE / ("reader-" + pin + ".sqlite3"))
    if action == "seal":
        print(seal(db,cases,pin))
        return
    with rev.HTTPServer(("127.0.0.1",4607), rev.Review) as server:
        server.db, server.cases, server.secret = db, cases, secrets.token_bytes(32)
        server.serve_forever()


if __name__ == "__main__":
    main(sys.argv[1])
