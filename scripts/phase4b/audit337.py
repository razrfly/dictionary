"""Read-only #337 receipt replay. Never load a provider, prompt or raw response."""
import hashlib
import json
import re
from collections import Counter, defaultdict
from account import ROOT, query

DB = "devils_dictionary_testp4b1prep"
CONTROL = "generic-editor"
SEATS = {"voltaire", "hitchens", "bierce", "le-guin", "vonnegut"}


def rows(sql):
    return json.loads(query(DB, f"select coalesce(json_agg(r),'[]') from ({sql}) r"))


def audit(key, events, attempts, start, end):
    claim = events["claimed"]
    ids = claim["candidate_ids"]
    bindings = claim["bindings"]
    names = [b["persona"] for b in bindings]
    issues = []
    seats = {}
    counts = Counter()
    control = Counter()
    total = sum(a["charge"] for a in attempts)
    if len(set(ids)) != len(ids) or len(set(names)) != len(names):
        issues.append("duplicate_identity")
    expected = ({CONTROL} if key.startswith("control-") else SEATS if key.endswith("-v24") else SEATS | {CONTROL})
    if set(names) != expected:
        issues.append("roster")
    if Counter(a["arm"] for a in attempts) != Counter(names):
        issues.append("attempt_set")
    digest = hashlib.sha256(json.dumps(bindings, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
    if start.get("packet") != claim["packet"] or start.get("requests") != digest:
        issues.append("start_binding")
    if end.get("stopped") is not True or end.get("charged_ms") != total or start.get("day") != end.get("day"):
        issues.append("shutdown_or_total")
    for binding in bindings:
        name = binding["persona"]
        receipt = events.get("receipt-" + name, {})
        validated = events.get("validated-" + name, {})
        started = events.get("started-" + name, {})
        attempt = next((a for a in attempts if a["arm"] == name), None)
        if not attempt:
            seats[name] = {"transport": "missing"}
            continue
        if not (started.get("request_key") == attempt["request_key"] == key + ":" + name
                and receipt.get("attempt_id") == attempt["id"]
                and receipt.get("packet_hash") == attempt["packet_hash"] == claim["packet"]
                and receipt.get("model_config_id") == attempt["model_config_id"] == binding["binding"]["model_config_id"]
                and receipt.get("prompt_sha256") == attempt["prompt_sha256"] == binding["prompt"]
                and receipt.get("state") == attempt["state"] == "completed"
                and receipt.get("outcome") == attempt["outcome"]
                and receipt.get("transport_retries") == attempt["transport_retries"] == 0):
            issues.append(name + ":identity_or_transport")
        if not (attempt["reserve"] == attempt["release"] == attempt["reserved_ms"] == started.get("reserved_ms")
                and attempt["charges"] == 1 and attempt["settled"] and attempt["charge"] >= 0):
            issues.append(name + ":ledger")
        valid = attempt["outcome"] in ("accepted", "abstained")
        votes = validated.get("votes", [])
        if valid and (validated.get("decision") != attempt["outcome"] or
                      Counter(v["id"] for v in votes) != Counter(ids)):
            issues.append(name + ":ballot")
        if not valid and validated:
            issues.append(name + ":unexpected_validation")
        for vote in votes:
            if vote["decision"] == "yes":
                (control if name == CONTROL else counts)[vote["id"]] += 1
        reasons = [r for r in attempt["refusal_reasons"] or [] if re.fullmatch(r"rank_\d+_[a-z_]+", r)]
        seats[name] = dict(transport=attempt["state"], ballot=attempt["outcome"],
                           charged_ms=attempt["charge"], retries=attempt["transport_retries"],
                           rule_codes=reasons, rejected_text="unknown" if not valid else None,
                           decisions={v["id"]: v["decision"] for v in votes},
                           last_step="validated" if valid else "receipt",
                           remedy=None if valid else "offline rule review before new version")
    result = events.get("complete")
    if result and any(s.get("ballot") not in ("accepted","abstained") for s in seats.values()):
        issues.append("invalid_completion")
    if bool(result) == ("stopped" in events):
        issues.append("terminal_state")
    arms = {}
    for arm, support, threshold in [("panel", counts, 4), ("generic", control, 1)]:
        if (arm == "panel" and not SEATS.intersection(names)) or (arm == "generic" and CONTROL not in names):
            continue
        recorded = (result or {}) if arm == "panel" else (result or {}).get("control", {})
        chosen = recorded.get("selected")
        if chosen is not None and (len(set(chosen)) != len(chosen) or
                                   any(i not in ids or support[i] < threshold for i in chosen)):
            issues.append(arm + ":quorum")
        if any(support[i] != n for i, n in recorded.get("counts", {}).items()):
            issues.append(arm + ":counts")
        for row in recorded.get("receipt", []):
            actual = sorted(n for n, seat in seats.items() if (n == CONTROL) == (arm == "generic")
                            and seat.get("decisions", {}).get(row["id"]) == "yes")
            if sorted(row["voters"]) != actual:
                issues.append(arm + ":receipt")
        derived = None
        if "receipt" in recorded:
            winners = [r for r in recorded["receipt"] if r["status"] == "chosen"]
            enough = len(winners) >= 3 and len({r["kind"] for r in winners}) >= 2
            derived = [r["id"] for r in winners] if enough else []
        elif "reasons" in recorded:
            derived = [item for role in ("definition", "example", "news")
                       for item, reason in recorded["reasons"].items() if reason == "selected " + role]
        if derived != chosen or (result and chosen is None):
            issues.append(arm + ":selection")
        arms[arm] = dict(support=dict(support), selected=chosen, replayed=derived,
                         quorum=[i for i in ids if support[i] >= threshold],
                         disposition=recorded.get("reasons") or {r["id"]:r["status"] for r in recorded.get("receipt",[])},
                         edition="unknown" if chosen is None else "selected" if chosen else "no_consensus")
    return dict(key=key, seats=seats, arms=arms, issues=issues, charged_ms=total,
                wall_ms=end.get("wall_ms"), evidence="historical identity only", rendered="unknown",
                owner_rating="unknown", terminal="complete" if result else "stopped" if "stopped" in events else "missing")


def replay():
    if query(DB, "select system_identifier,current_setting('transaction_read_only') from pg_control_system()") != "7693849764459364596|on":
        raise RuntimeError("wrong cluster or writable session")
    events = defaultdict(dict)
    attempts = defaultdict(list)
    for row in rows("select panel,event,data from pilot_events where panel ~ '^(private-336-|private-.*-v24$|matched-v25-|control-v25-)'"):
        events[row["panel"]][row["event"]] = row["data"]
    for row in rows("""select a.id,a.request_key,a.arm,a.packet_hash,a.prompt_sha256,a.state,
        a.model_config_id,a.outcome,a.transport_retries,a.reserved_ms,a.refusal_reasons,
        a.settled_at is not null settled,count(*) filter(where kind='charge') charges,
        coalesce(sum(amount_ms) filter(where kind='charge'),0) charge,
        sum(amount_ms) filter(where kind='reserve') reserve,sum(amount_ms) filter(where kind='release') release
        from inference_attempts a left join inference_ledger_entries l on a.id=l.attempt_id
        where a.request_key ~ '^(private-336-|private-.*-v24:|matched-v25-|control-v25-)' group by a.id"""):
        attempts[row["request_key"].split(":")[0]].append(row)
    result = []
    seen = set()
    for key in sorted(events, key=lambda k: min((a["id"] for a in attempts[k]),default=0)):
        ev = events[key]
        word = key.split("-")[1 if key.endswith("-v24") else 2]
        family = key.split("-")[-1] if key.startswith("private") else "control" if key.startswith("control") else "refresh" if word in seen else "first_v25"
        if key.startswith("matched"):
            seen.add(word)
        base = "v24-" + word + "-" + ev["claimed"]["packet"] if family == "v24" else key
        def read(suffix):
            path = ROOT / ("pilot-" + base + "-" + suffix + ".json")
            return json.loads(path.read_text()) if path.exists() else {}
        entry = audit(key, ev, attempts[key], read("start"), read("end"))
        entry.update(word=word, family=family)
        if family == "v8" and word == "nepotism":
            entry.update(owner_rating="approved_unscored", rendered="historical_owner_review",
                         review_source="336#issuecomment-7872459575")
        result.append(entry)
    issues = []
    for family, expected in (("v24",25),("control",25),("first_v25",25),("v8",5)):
        if len({r["word"] for r in result if r["family"] == family}) != expected:
            issues.append("coverage:" + family)
    summary = {}
    for family in sorted({r["family"] for r in result}):
        group = [r for r in result if r["family"] == family]
        seats = [(name, seat) for r in group for name, seat in r["seats"].items()]
        summary[family] = dict(runs=len(group), attempts=len(seats),
            panel_ms=sum(s.get("charged_ms", 0) for n,s in seats if n != CONTROL),
            control_ms=sum(s.get("charged_ms", 0) for n,s in seats if n == CONTROL),
            terminal_counts=dict(Counter(r["terminal"] for r in group)),
            rule_counts=dict(Counter(rule for _,s in seats for rule in
                {re.sub(r"^rank_\d+_", "", code) for code in s.get("rule_codes", [])})))
    return dict(issues=issues, records=result, summary=summary, orphan_attempts=sorted(set(attempts)-set(events)),
                substitutions=[dict(original="propaganda",state="thin",replacement="ambition",source="V8 operator record")])


if __name__ == "__main__":
    report = replay()
    print(json.dumps(report, sort_keys=True))
    if report["issues"] or report["orphan_attempts"] or any(r["issues"] for r in report["records"]):
        raise SystemExit(1)
