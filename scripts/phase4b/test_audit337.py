"""Synthetic audit regressions. No DB, private receipts, or network."""
import hashlib
import json
import unittest
from audit337 import audit, CONTROL


class ReceiptTests(unittest.TestCase):
    def setUp(self):
        self.key = "control-v25-test"
        binding = dict(persona=CONTROL, binding=dict(model_config_id=3), prompt="p")
        self.start = dict(day="d",packet="h",requests=hashlib.sha256(
            json.dumps([binding],sort_keys=True,separators=(",",":")).encode()).hexdigest())
        self.end = dict(stopped=True,day="d",charged_ms=3,wall_ms=5)
        shared = dict(model_config_id=3,prompt_sha256="p",state="completed",outcome="accepted",
                      packet_hash="h",transport_retries=0)
        started = dict(request_key=self.key+":"+CONTROL,reserved_ms=10)
        self.attempt = dict(**shared,**started,id=7,arm=CONTROL,reserve=10,release=10,
                            charge=3,refusal_reasons=[],charges=1,settled=True)
        self.events = {
            "claimed":dict(candidate_ids=["x"],bindings=[binding],packet="h"),
            "started-"+CONTROL:started,
            "receipt-"+CONTROL:dict(**shared,attempt_id=7),
            "validated-"+CONTROL:dict(decision="accepted",votes=[dict(id="x",decision="yes",reason="PRIVATE")]),
            "complete":dict(control=dict(counts={"x":1},selected=["x"],reasons={"x":"selected definition"}))
        }

    def check(self):
        return audit(self.key,self.events,[self.attempt],self.start,self.end)

    def test_control_and_redaction(self):
        report = self.check()
        self.assertEqual(report["issues"],[])
        self.assertNotIn("PRIVATE",json.dumps(report))
        self.assertEqual(report["arms"]["generic"]["replayed"],["x"])

    def test_charge_and_shutdown(self):
        self.attempt.update(release=0,charges=2)
        self.end["stopped"] = False
        self.assertIn(CONTROL+":ledger",self.check()["issues"])
        self.assertIn("shutdown_or_total",self.check()["issues"])

    def test_identity(self):
        self.attempt.update(packet_hash="edited",transport_retries=1)
        self.events["claimed"]["bindings"][0]["prompt"]="other"
        self.assertIn("start_binding",self.check()["issues"])
        self.assertIn(CONTROL+":identity_or_transport",self.check()["issues"])

    def test_tampered_selection(self):
        self.events["complete"]["control"]["selected"]=["other"]
        self.assertIn("generic:selection",self.check()["issues"])
        self.assertIn("generic:quorum",self.check()["issues"])


if __name__ == "__main__":
    unittest.main()
