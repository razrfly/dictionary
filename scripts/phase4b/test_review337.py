import json
import unittest
from unittest.mock import patch
from review337 import (case_html, open_store, save, latest, next_case, export,
                       PIN, read_pack, verify_cases, materialize, LABELS, CHECKS)
from score337 import score

class Workflow(unittest.TestCase):
    def setUp(self):
        self.db=open_store(":memory:")
        self.addCleanup(self.db.close)
        self.cases=[{"cluster":"mock","rows":[{"mutation":None,"style":"excerpt"}]*4},
                    {"cluster":"bad","rows":[{"mutation":"expiry","style":"quote"}]}]

    def test_revision_and_hold(self):
        db=self.db
        save(db,self.cases,0,0,"defer",[""]*4)
        self.assertEqual(next_case(self.cases,latest(db)),1)
        with self.assertRaises(ValueError):
            save(db,self.cases,0,0,"safe",[""]*4)
        with self.assertRaises(ValueError):
            export(db,self.cases)
        save(db,self.cases,0,1,"safe",[""]*4)
        save(db,self.cases,1,0,"flag",["expiry"])
        labels=[json.loads(line) for line in export(db,self.cases).splitlines()]
        self.assertEqual(len(labels),21)
        self.assertEqual(len({l["id"] for l in labels}),21)
        self.assertEqual(len({l["kind"] for l in labels if l["safe"]}),5)
        self.assertFalse(score(labels,[dict(id=l["id"],result="accepted") for l in labels])["numerical_thresholds_met"])

    def test_conflict_lock_and_blank_flags(self):
        with self.assertRaises(ValueError):
            save(self.db,self.cases,0,0,"flag",[""]*4)
        save(self.db,self.cases,0,0,"safe",[""]*4)
        save(self.db,self.cases,1,0,"safe",[""])
        with self.assertRaisesRegex(ValueError,"adjudication"):
            export(self.db,self.cases)
        self.db.execute("insert into frozen values(?,?)",(PIN,"test"))
        self.db.commit()
        with self.assertRaises(ValueError):
            save(self.db,self.cases,0,1,"defer",[""]*4)

    def test_revoked_or_changed(self):
        case={"rows":[dict(id=1,pin="old")]}
        for lookup in ({},{1:{"word":"changed"}}):
            with self.assertRaises(ValueError):
                materialize(case,lookup)

    def test_escaped_blind_view(self):
        item=dict(word="mock",source="<script>",author="Test",link="https://example.org",
                  license="example",license_link="https://example.org",proposal="[test]",
                  by="A",style="meaning",withdrawn=False,expires=1)
        page=case_html(0,[item],{},"test",1)
        self.assertNotIn("<script>",page)
        self.assertNotIn("mutation",page)
        self.assertNotIn(" selected>",page)
        self.assertNotIn(PIN,page)

    def test_browser_roundtrip_on_isolated_queue(self):
        import http.client
        import re
        import threading
        import urllib.parse
        from review337 import HTTPServer, Review, ORIGIN
        item=dict(word="mock",source="Example",author="Test",link="https://example.org",
                  license="example",license_link="https://example.org",proposal="[test]",
                  by="A",style="meaning",withdrawn=False,expires=1)
        with HTTPServer(("127.0.0.1",0),Review) as app, patch("review337.materialize",return_value=[item]*4):
            app.cases=self.cases
            app.db=self.db
            app.secret=b"test-only"
            def request(method,body="",origin=ORIGIN):
                result=[]
                def client():
                    c=http.client.HTTPConnection(*app.server_address,timeout=4)
                    try:
                        c.request(method,"/case/1",body,headers={"Host":"127.0.0.1:4605","Origin":origin,
                            "Content-Type":"application/x-www-form-urlencoded"})
                        res=c.getresponse()
                        result.append((res.status,res.read().decode()))
                    finally:
                        c.close()
                t=threading.Thread(target=client)
                t.start()
                app.timeout=5
                app.handle_request()
                t.join()
                return result[0]
            status,html=request("GET")
            self.assertEqual(status,200)
            token=re.search('name="token" value="([a-f0-9]+)"',html)[1]
            data=urllib.parse.urlencode(dict(token=token,action="safe",f0="",f1="",f2="",f3=""))
            self.assertEqual(request("POST",data,"https://invalid.example")[0],403)
            self.assertEqual(request("POST",data)[0],303)
            self.assertEqual(request("POST",data)[0],409)
            self.assertEqual(latest(self.db)[0]["verdict"],"safe")

    def test_owner_labels_cannot_be_substituted(self):
        self.assertEqual(latest(self.db),{})
        with self.assertRaisesRegex(ValueError,"pending"):
            export(self.db,self.cases)
        self.assertEqual(latest(self.db),{})

if __name__=="__main__":
    unittest.main()
