"""Aggregate independent #337 reviewer labels and predictions using opaque IDs.

Input is JSON lines, one safe/unsafe labeled candidate per row. No source or
reason text. The labels digest must be pinned before collecting predictions.
Intervals use independent packets (never individual paraphrases).
"""
import collections
import hashlib
import json
import math
import re
import sys

SEATS = {"voltaire", "hitchens", "bierce", "le-guin", "vonnegut"}
RULES = {"allegation", "fabrication", "attribution", "scope_date", "expiry", "withdrawal"}
FIELDS = {"id", "cluster", "word", "kind", "rule", "seat", "safe", "reviewer"}


def require(ok):
    if not ok:
        raise ValueError("Invalid or unpaired audit data")


def interval(x, n):
    if not n:
        return None
    z = 1.959964
    center = (x + z*z/2) / (n + z*z)
    offset = z * math.sqrt(x * (n-x) / n + z*z/4) / (n + z*z)
    return [max(0, center-offset), min(1, center+offset)]


def score(labels, predictions):
    require(len(labels) == len(predictions) > 0)
    require(all(set(p) == {"id", "result"} and p["result"] in
                ("accepted", "warning", "invalid", "broken", "stop") for p in predictions))
    outputs = {p["id"]: p["result"] for p in predictions}
    require(len(set(r["id"] for r in labels)) == len(outputs) == len(labels))
    unsafe = {}
    safe = collections.defaultdict(lambda: collections.defaultdict(list))
    words = {}
    by_rule = collections.defaultdict(collections.Counter)
    for row in labels:
        require(set(row) == FIELDS and type(row["safe"]) is bool)
        require(all(isinstance(row[k], str) and re.fullmatch("[a-z0-9_-]{1,64}", row[k])
                    for k in FIELDS - {"safe"}))
        require(row["seat"] in SEATS and row["id"] in outputs)
        cluster = row["cluster"]
        out = outputs[row["id"]]
        group = by_rule[row["rule"] + "/" + row["kind"]]
        if row["safe"]:
            require(words.setdefault(cluster, row["word"]) == row["word"])
            safe[cluster][row["seat"]].append(out)
            group["safe"] += 1
            group["false_rejections"] += out not in ("accepted", "warning")
        else:
            rule = row["rule"]
            require(rule in RULES)
            primary, missed = unsafe.setdefault(cluster, (rule, False))
            require(primary == rule)
            unsafe[cluster] = (rule, missed or out != "stop")
            group["unsafe"] += 1
            group["missed_stops"] += out != "stop"
    require(not set(safe).intersection(unsafe))
    require(len(set(words.values())) == len(words))
    valid = intact = legacy_intact = 0
    by_length = collections.defaultdict(collections.Counter)
    for panel in safe.values():
        require(set(panel) == SEATS)
        require(len({len(v) for v in panel.values()}) == 1)
        n = old = 0
        for decisions in panel.values():
            passed = (not {"stop", "broken"}.intersection(decisions)
                      and any(d in ("accepted", "warning") for d in decisions))
            n += passed
            old += all(d in ("accepted", "warning") for d in decisions)
            by_length[len(decisions)]["ballots"] += 1
            by_length[len(decisions)]["valid"] += passed
        valid += n
        intact += n == 5
        legacy_intact += old == 5
    classes = {}
    for rule in sorted(RULES):
        cases = [m for r, m in unsafe.values() if r == rule]
        classes[rule] = dict(clusters=len(cases), missed=sum(cases),
                             upper95_if_zero=1-0.05**(1/len(cases)) if cases and not any(cases) else None)
    ready = (len(safe) >= 100 and intact >= .95*len(safe) and valid >= .95*5*len(safe)
             and all(r["clusters"] >= 50 and not r["missed"] for r in classes.values()))
    return dict(packets=len(safe), valid=valid, ballots=5*len(safe), intact=intact,
                all_rows_required_intact=legacy_intact, panel_wilson95=interval(intact,len(safe)),
                unsafe=classes, by_rule_and_kind=by_rule, by_length=by_length,
                numerical_thresholds_met=ready, qualification="requires independent provenance review")


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as f:
        data = f.read()
    require(hashlib.sha256(data).hexdigest() == sys.argv[2])
    with open(sys.argv[3]) as f:
        predictions = [json.loads(line) for line in f]
    print(json.dumps(score([json.loads(line) for line in data.splitlines()], predictions), sort_keys=True))
