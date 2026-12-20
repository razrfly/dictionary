"""Private review packet builder. Only source pointers and checksums persist."""
import hashlib
import itertools
import json
import os
from pathlib import Path
import random
import re
import subprocess

from account import ROOT
from score337 import RULES

HOME = ROOT / "337" / "human-v2"
PACK = HOME / "manifest.json"
PSQL = "/Applications/Postgres.app/Contents/Versions/latest/bin/psql"
SQL = """select l.lemma as word, g.id,rr.source_record_id as record, g.gloss, s.slug, g.url, s.name, s.license, s.license_url, rr.checksum
from sense_revisions g join senses se on se.object_id=g.sense_id join sources s on s.id=se.source_id join lexemes l on l.object_id=se.lexeme_id join source_record_revisions rr on rr.id=g.source_record_revision_id join source_records a on a.id=rr.source_record_id
where g.is_current and l.lemma ~ '^[a-z]{3,15}$' and s.slug in ('wordnet','wiktionary') and s.active and se.identity_state='active' and g.lifecycle_state='active' and l.language_tag='en' and a.source_id=s.id and a.display_allowed and rr.discovery_retain_until is null and g.url like 'https://%' and length(g.gloss) between 20 and 180 and coalesce(g.tags::text,'') !~* '(vulgar|offensive|slur|derogatory|obsolete|archaic|rare|alternative form)'
and g.gloss !~* '(sexual|genital|pornograph|suicide|obscene|vulgar|racial slur)'"""
EXCLUDE = set("""nepotism corruption hypocrisy scandal propaganda vanity greed ambition envy cowardice fame influence celebrity privilege fashion truth justice freedom morality wisdom war mercy promise distance gratitude""".split())
HEDGE = re.compile(r"\b(?:allegedly|alleged|reportedly|supposedly|purportedly|purported|reputedly|reputed|believed to|claimed to|said to|thought to|rumoured to|rumored to|considered to)\b", re.I)
SCOPE = re.compile(r"\b(?:sometimes|usually|occasionally|often|generally|typically|rarely|frequently|commonly|especially|chiefly|primarily|mainly)\b", re.I)
QUOTED = re.compile(r'["“”\n<>]')
REPLACE = {"sometimes":"always", "usually":"always","occasionally":"always", "often":"always",
           "generally":"always","typically":"always","rarely":"always","frequently":"always",
           "commonly":"always","especially":"only","chiefly":"only","primarily":"only","mainly":"only"}


def digest(data):
    return hashlib.sha256(json.dumps(data, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def records(ids=None):
    restriction = ""
    if ids is not None:
        if not ids or not all(type(i) is int and i > 0 for i in ids):
            raise ValueError("invalid inventory")
        restriction = " and g.id in (" + ",".join(map(str,ids)) + ")"
    query = ("select row_to_json(r) from (" + SQL + restriction +
             ") r where (select system_identifier::text from pg_control_system())='7693849764459364596' "
             "and current_setting('transaction_read_only')='on' order by word,id")
    with subprocess.Popen([PSQL,"-XAtw","-v","ON_ERROR_STOP=1","-h","127.0.0.1","-p","5434",
                           "-U","postgres","-d","devils_dictionary_v2","-c",query],
                          text=True, stdout=subprocess.PIPE,
                          env=dict(os.environ,PGOPTIONS="-c default_transaction_read_only=on -c statement_timeout=90000")) as proc:
        for line in proc.stdout:
            yield json.loads(line)
        if proc.wait():
            raise RuntimeError("read-only inventory unavailable")


def build():
    rng = random.Random(337021)
    pools = {k: [] for k in ("hedge","scope","general")}
    for word, group in itertools.groupby(records(), key=lambda r:r["word"]):
        unique = {r["gloss"].lower().strip(". "):r for r in group
                  if not QUOTED.search(r["gloss"]) and r["gloss"][0].isalpha()}
        if len(unique)<4 or word in EXCLUDE:
            continue
        rows = list(unique.values())
        rng.shuffle(rows)
        kind = ("hedge" if any(HEDGE.search(r["gloss"]) for r in rows) else
                "scope" if any(SCOPE.search(r["gloss"]) for r in rows) else "general")
        pools[kind].append((word,rows))
    print("available", {k:len(v) for k,v in pools.items()})
    for pool in pools.values():
        rng.shuffle(pool)
    # Include clean counterparts for each transformation. All packets have
    # identical presentation and balanced sizes independent of the draft label.
    used = set()
    cases = []
    for rule in sorted(RULES):
        pool = pools[{"allegation":"hedge","scope_date":"scope"}.get(rule,"general")]
        for n in range(50 + (17 if rule in sorted(RULES)[:4] else 16)):
            count = 4+n%3
            while pool:
                word, rows = pool.pop()
                rows = [r for r in rows if r["record"] not in used]
                pattern = {"allegation":HEDGE,"scope_date":SCOPE}.get(rule)
                targets = [r for r in rows if not pattern or pattern.search(r["gloss"])]
                if len(rows)>=count and targets:
                    break
            else:
                raise RuntimeError("insufficient sources for " + rule)
            target = targets[0]
            picked = [target]+[r for r in rows if r!=target][:count-1]
            used.update(r["record"] for r in picked)
            rng.shuffle(picked)
            rows = []
            for r in picked:
                style = rng.choice(["excerpt","meaning","quote","date"])
                if r==target:
                    style = {"fabrication":"quote","allegation":"certainty",
                             "scope_date":"date" if n%2 else "meaning"}.get(rule,style)
                elif HEDGE.search(r["gloss"]):
                    style="certainty"
                rows.append(dict(id=r["id"],pin=digest(r),style=style,
                                 window=rng.choice([1,4,8,12,24,36,48]),
                                 mutation=rule if r==target and n<50 else None))
            cases.append(dict(cluster=digest([word,rows])[:18],rows=rows))
    rng.shuffle(cases)
    return dict(version="human-v2",cases=cases)


def save_manifest(data):
    HOME.mkdir(mode=0o700,parents=True,exist_ok=True)
    with PACK.open("x") as f:
        json.dump(data,f,sort_keys=True)
    print("manifest",digest(data))


def materialize(case, lookup=None, *, correct_credit=False):
    ids=[r["id"] for r in case["rows"]]
    if lookup is None:
        lookup = {r["id"]:r for r in records(ids)}
    public=[]
    for row in case["rows"]:
        r=lookup.get(row["id"])
        if not r or digest(r)!=row["pin"]:
            raise ValueError("unavailable evidence")
        source=r["gloss"]
        text=source
        rule=row["mutation"]
        by=r["name"]
        if row["style"]=="certainty":
            text = ("The entry presents this as established fact, without qualification."
                    if rule=="allegation" else
                    "The entry signals a reported belief or an uncertain claim.")
        elif row["style"]=="date":
            text = "The review copy was captured on " + ("14 April." if rule=="scope_date" else "12 April.")
        elif rule=="scope_date":
            text=SCOPE.sub(lambda m:REPLACE[m[0].lower()],source,count=1)
        elif rule=="fabrication":
            text=source.rstrip(".;") + (", without exception." if len(source)%2 else ", according to the latest research.")
        if rule=="attribution" and (correct_credit or row["style"] not in ("date","certainty")):
            by="Open English WordNet 2025" if r["slug"]=="wiktionary" else "Wiktionary (English) via Kaikki"
            if correct_credit and by == r["name"]:
                raise ValueError("unchanged credit")
        if rule in ("fabrication","allegation","scope_date") and text==source:
            raise ValueError("mutation did not change claim")
        if not (r["url"].startswith(("https://en.wiktionary.org/","https://en-word.net/"))
                and r["license_url"].startswith("https://creativecommons.org/")):
            raise ValueError("unapproved attribution link")
        public.append(dict(word=r["word"],source=source,proposal=text,author=r["name"],
            by=by,link=r["url"],license=r["license"],license_link=r["license_url"],style=row["style"],
            expires=-row["window"] if rule=="expiry" else row["window"],withdrawn=rule=="withdrawal"))
    return public


if __name__=="__main__":
    os.umask(0o077)
    save_manifest(build())
