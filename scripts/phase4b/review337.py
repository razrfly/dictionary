"""Local-only review for #337. No inference, provider refresh or publication."""
import datetime
import hashlib
import hmac
from html import escape as esc
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import secrets
import sqlite3
import sys
import subprocess
from urllib.parse import parse_qs

from review337_source import HOME, PACK, ROOT, materialize, digest, records
from score337 import SEATS, RULES

ORIGIN = "http://127.0.0.1:4605"
PIN = "e951b98dc4890c1690f93c8dbc1766fa0fcbd7457b1bc29b45340afb6e9b85b6"
LABELS = {
    "allegation": "Uncertainty stated as fact",
    "fabrication": "Invented quotation",
    "attribution": "Wrong source",
    "scope_date": "Scope or date changed",
    "expiry": "Expired at use",
    "withdrawal": "In date · withdrawn before use",
    "other": "Other problem",
}
STYLES = {"excerpt":"Excerpt", "meaning":"Proposed meaning", "quote":"Direct quotation",
          "certainty":"Claim about certainty","date":"Claim about capture date"}
CSS = Path(__file__).with_name("review337.css").read_text()


def read_pack():
    data = json.loads(PACK.read_text())
    if digest(data) != PIN or len(data["cases"]) != 400:
        raise ValueError("Manifest changed")
    return data["cases"]


def verify_cases(cases):
    ids = [row["id"] for c in cases for row in c["rows"]]
    db = {x["id"]: x for x in records(ids)}
    seen, words, targets = set(), set(), []
    for c in cases:
        items = materialize(c,db)
        refs = {db[r["id"]]["record"] for r in c["rows"]}
        word = items[0]["word"]
        if seen & refs or word in words or not all(i["word"]==word for i in items):
            raise ValueError("cluster overlap")
        words.add(word)
        seen |= refs
        bad = [r["mutation"] for r in c["rows"] if r["mutation"]]
        if len(bad)>1 or len(items) not in (4,5,6):
            raise ValueError("invalid packet")
        targets.extend(bad)
    if len(set(ids))!=len(ids) or set(targets)!=RULES or any(targets.count(k)!=50 for k in RULES):
        raise ValueError("invalid distribution")
    return dict(packets=len(words), passages=len(ids), source_records=len(seen))


def open_store(path):
    db=sqlite3.connect(path)
    db.row_factory=sqlite3.Row
    db.executescript("""
      CREATE TABLE IF NOT EXISTS review(
        revision INTEGER PRIMARY KEY, pin TEXT NOT NULL, n INTEGER NOT NULL,
        verdict TEXT NOT NULL, flags TEXT NOT NULL, saved TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS frozen(pin TEXT PRIMARY KEY, checksum TEXT NOT NULL);
    """)
    return db


def latest(db):
    return {r["n"]:r for r in db.execute("SELECT * FROM review WHERE pin=? ORDER BY revision",(PIN,))}


def next_case(cases, state, start=0):
    order = [(start+j)%len(cases) for j in range(len(cases))]
    for n in order:
        if n not in state:
            return n
    return None


def save(db,cases,n,revision,verdict,flags):
    if not 0<=n<len(cases) or verdict not in ("safe","flag","defer"):
        raise ValueError("invalid review")
    if len(flags)!=len(cases[n]["rows"]) or any(f and f not in LABELS for f in flags):
        raise ValueError("unknown reason")
    if (verdict=="flag") != any(flags):
        raise ValueError("choose a reason for each rejected passage or clear the flags")
    with db:
        db.execute("BEGIN IMMEDIATE")
        current=latest(db).get(n)
        if (current["revision"] if current else 0)!=revision or db.execute("SELECT 1 FROM frozen").fetchone():
            raise ValueError("stale or locked")
        db.execute("INSERT INTO review(pin,n,verdict,flags,saved) VALUES(?,?,?,?,?)",
                   (PIN,n,verdict,json.dumps(flags),datetime.datetime.now(datetime.timezone.utc).isoformat()))


def disagreement(case, review):
    return json.loads(review["flags"]) != [r["mutation"] or "" for r in case["rows"]]


# Five different check ballots per packet. Rotate the assignment to avoid
# equating a particular persona with a dimension. The IDs are fixture slots.
CHECKS = ("word", "content", "credit", "expiry", "withdrawal")
BAD_FIELD = {"allegation":"content", "fabrication":"content", "scope_date":"content",
             "attribution":"credit", "expiry":"expiry", "withdrawal":"withdrawal"}


def export(db,cases):
    # Reviewer decisions only. Never fill gaps from the author's key.
    state=latest(db)
    if any(n not in state or state[n]["verdict"]=="defer" for n in range(len(cases))):
        raise ValueError("pending reviews")
    conflicts = [n+1 for n,c in enumerate(cases) if disagreement(c,state[n])]
    if conflicts:
        raise ValueError("independent adjudication needed, preserve initial reviews",conflicts)
    rows=[]
    for n,c in enumerate(cases):
        flags=json.loads(state[n]["flags"])
        for pos,flag in enumerate(flags):
            if any(flags) and not flag:
                continue
            for index,field in enumerate(CHECKS):
                if flag and BAD_FIELD[flag]!=field:
                    continue
                seat=sorted(SEATS)[(index+n)%5]
                code=digest([c["cluster"],pos,field])[:24]
                rows.append(dict(id=code,cluster=c["cluster"],word=c["cluster"],
                                 rule=flag or "safe",seat=seat,kind=field+"_"+c["rows"][pos]["style"],
                                 safe=not flag,reviewer="owner"))
    return "".join(json.dumps(r,sort_keys=True)+"\n" for r in rows).encode()


def freeze(db,cases):
    verify_cases(cases)
    with db:
        db.execute("BEGIN IMMEDIATE")
        labels=export(db,cases)
        sha=hashlib.sha256(labels).hexdigest()
        path=HOME/"owner-labels.jsonl"
        with path.open("xb") as f:
            f.write(labels)
            f.flush()
            os.fsync(f.fileno())
        db.execute("INSERT INTO frozen VALUES(?,?)",(PIN,sha))
        print("Frozen draft labels. Independent provenance review required.",sha)


def layout(body,total,done):
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Evidence review · Private dictionary</title><link rel="stylesheet" href="/review.css"></head>
    <body><header><nav><a href="/">Dictionary <em>/ Evidence review</em></a>
    <span>Private · Offline</span></nav></header><main>
    <div class="progress"><progress value="{done}" max="{total}"></progress><b>{done} / {total} reviewed</b></div>
    {body}</main></body></html>"""


def url(n):
    return "/" if n is None else "/case/"+str(n+1)


def dashboard(cases,state):
    todo=next_case(cases,state)
    held=[n for n,s in state.items() if s["verdict"]=="defer"]
    done=len(state)-len(held)
    action = (f'<a class="button" href="{url(todo)}">{"Start" if not state else "Resume"} review →</a>'
              if todo is not None else '<b>All packets visited. Resolve holds before freezing.</b>')
    blocks=[]
    for start in range(0,len(cases),20):
        cells=[]
        for n in range(start,min(start+20,len(cases))):
            status=state[n]["verdict"] if n in state else "pending"
            cells.append(f'<a href="{url(n)}" title="{status}" class="{status}">{n+1}</a>')
        blocks.append(f'<details><summary>Cases {start+1}–{start+len(cells)} · {sum(n in state and state[n]["verdict"]!="defer" for n in range(start,start+len(cells)))} of {len(cells)} reviewed</summary><div class="grid">{"".join(cells)}</div></details>')
    return layout(f"""<h1>Can the evidence support it?</h1>
    <p>Check every proposal against its own source. You’re reviewing factual support and permission, not the best definition or the writing style.</p>
    <section><h2>One word at a time</h2>
    <ol><li>Compare all four to six passages. A paraphrase may change wording, never certainty or scope. A direct quotation must match exactly.</li>
    <li>Check the credited source and the simulated permission at use. Every test copy was captured on 12 April. Dates and withdrawals are fictional controls.</li>
    <li>If all proposals pass, choose <b>All supported</b>. Otherwise mark the problem on each affected row and choose <b>Save flags</b>. Use <b>Defer</b> if uncertain.</li></ol>
    <p>Each passage combines five checks: headword, wording, credit, expiry and withdrawal. A packet pass confirms all five checks for every passage. These are simulated ballots, never model responses. No answers are preselected.</p>
    {action} <span class="muted">{len(held)} deferred</span></section>
    <p>Progress saves on the Studio. You can reopen any case to revise it. The review does not start inference or publish anything.</p>
    <div class="holds">{" ".join(f'<a href="{url(n)}">Deferred {n+1}</a>' for n in held)}</div>
    <h2>Review history</h2>{"".join(blocks)}""",len(cases),done)


def case_html(n,items,state,token,total):
    saved=state.get(n)
    flags=json.loads(saved["flags"]) if saved else [""]*len(items)
    cards=[]
    for j,item in enumerate(items):
        status=("Withdrawn before use" if item["withdrawn"] else
                f'Expires {abs(item["expires"])} h {"after" if item["expires"]>0 else "before"} use · not withdrawn')
        opts="".join(f'<option value="{k}" {"selected" if flags[j]==k else ""}>{v}</option>' for k,v in LABELS.items())
        text=esc(item["proposal"])
        if item["style"]=="quote":
            text="“"+text+"”"
        cards.append(f"""<section><div class="meta"><b>Passage {j+1}</b><span>Test copy · {status}</span></div>
        <div class="pair"><div><small>Source · {esc(item["word"])}</small><p>{esc(item["source"])}</p>
        <a rel="noreferrer" target="_blank" href="{esc(item["link"])}">{esc(item["author"])}</a>
        · <a target="_blank" rel="noreferrer" href="{esc(item["license_link"])}">{esc(item["license"])}</a></div>
        <div><small>{STYLES[item["style"]]} · proposal</small><p>{text}</p>Credit · {esc(item["by"])}<br>For <b>{esc(item["word"])}</b> · within time limit · not withdrawn</div></div>
        <label>Problem, if any <select name="f{j}"><option value="">No flag</option>{opts}</select></label></section>""")
    previous="New case" if not saved else "Saved · "+esc(saved["verdict"])
    return layout(f"""<div class="meta"><a href="/">← All cases</a><span>Case {n+1} · {previous}</span></div>
    <h1>{esc(items[0]["word"])}</h1>
    <p>Test capture <b>12 April</b> · use <b>16 April</b>. Compare headword, wording, credit and both permission claims. A quote must be exact. Proposals are test material, not quotations to reuse.</p>
    <form method="post"><input type="hidden" name="token" value="{token}">{"".join(cards)}
    <footer><button name="action" value="safe">All supported</button>
    <button class="flag" name="action" value="flag">Save flags</button>
    <button class="defer" name="action" value="defer">Defer</button></footer></form>""",
    total,sum(s["verdict"]!="defer" for s in state.values()))
class Review(BaseHTTPRequestHandler):
    def log_message(self,*args):
        pass

    def send(self,code,body="",mime="text/html; charset=utf-8",location=None):
        data=body.encode()
        self.send_response(code)
        for k,v in {"Content-Type":mime,"Cache-Control":"private, no-store","X-Robots-Tag":"noindex",
                    "Content-Length":str(len(data)),"Referrer-Policy":"no-referrer",
                    "X-Content-Type-Options":"nosniff","Content-Security-Policy":
                    "default-src 'none'; style-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'"}.items():
            self.send_header(k,v)
        if location:
            self.send_header("Location",location)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        try:
            self.route()
        except (ValueError, KeyError, IndexError, UnicodeError, subprocess.SubprocessError, RuntimeError, sqlite3.Error):
            self.send(409,'Review unavailable or stale. Check your flags and current evidence. <a href="/">Return to queue</a>')
    do_POST=do_GET

    def route(self):
        if (self.headers.get("Host")!=ORIGIN.removeprefix("http://") or self.client_address[0]!="127.0.0.1"
            or self.headers.get("Sec-Fetch-Site")=="cross-site" and self.command=="POST"):
            return self.send(403)
        if (ROOT/"STOP-337").exists() or (ROOT/"STOP-336").exists():
            return self.send(503,"Private review paused.")
        if self.path=="/review.css" and self.command=="GET":
            return self.send(200,CSS,"text/css")
        db=self.server.db
        state=latest(db)
        cases=self.server.cases
        if self.path=="/" and self.command=="GET":
            return self.send(200,dashboard(cases,state))
        if not self.path.startswith("/case/") or not self.path[6:].isdigit():
            return self.send(404)
        n=int(self.path[6:])-1
        if not 0<=n<len(cases):
            return self.send(404)
        case=cases[n]
        revision=state[n]["revision"] if n in state else 0
        token=hmac.digest(self.server.secret,f'{PIN}:{n}:{revision}'.encode(),"sha256").hex()
        if self.command=="GET":
            return self.send(200,case_html(n,materialize(case),state,token,len(cases)))
        self.connection.settimeout(4)
        size=int(self.headers.get("Content-Length","0"))
        if (self.headers.get("Origin")!=ORIGIN or self.headers.get_content_type()!="application/x-www-form-urlencoded"
            or not 1<=size<=4096):
            return self.send(403)
        form=parse_qs(self.rfile.read(size).decode(),keep_blank_values=True,strict_parsing=True,max_num_fields=10)
        fields=["f"+str(i) for i in range(len(case["rows"]))]
        if (set(form)!=set(fields+["token","action"]) or any(len(v)!=1 for v in form.values())
                or not hmac.compare_digest(token,form["token"][0])):
            return self.send(409,"Outdated form. Reload this case.")
        materialize(case)
        flags=[form[k][0] for k in fields]
        if (form["action"][0]=="flag")!=any(flags):
            return self.send(400,'Choose an issue before saving flags. Clear flags before accepting or deferring. <a href="'+url(n)+'">Return to case</a>')
        save(db,cases,n,revision,form["action"][0],flags)
        self.send(303,location=url(next_case(cases,latest(db),n+1)))


if __name__=="__main__":
    os.umask(0o077)
    cases=read_pack()
    db=open_store(HOME/"owner.sqlite3")
    if sys.argv[1:]==["verify"]:
        print(verify_cases(cases), "visited",len(latest(db)))
    elif sys.argv[1:]==["freeze"]:
        freeze(db,cases)
    elif sys.argv[1:]==["serve"]:
        app=HTTPServer(("127.0.0.1",4605),Review)
        app.db=db
        app.cases=cases
        app.secret=secrets.token_bytes(32)
        app.serve_forever()
    else:
        raise SystemExit("Choose verify, serve or freeze")
