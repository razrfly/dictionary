import unittest
from unittest.mock import patch
import independent337 as audit
import review337 as rev


class AuditTest(unittest.TestCase):
    def test_credit_is_orthogonal_to_capture_date(self):
        record = dict(gloss="Example.", name="Wiktionary (English) via Kaikki",
                      slug="wiktionary", word="example", license="test",
                      url="https://en.wiktionary.org/wiki/example",
                      license_url="https://creativecommons.org/licenses/")
        row = dict(id=1, pin=rev.digest(record), style="date", mutation="attribution", window=2)
        case = dict(rows=[row])
        old = audit.original(case,{1:record})[0]
        new = audit.render(case,{1:record})[0]
        self.assertEqual(old["by"],old["author"])
        self.assertEqual(old["proposal"],new["proposal"])
        self.assertEqual(audit.inspect_row(new),"conflict")
        self.assertEqual(audit.inspect_row(old),"match")
        self.assertEqual(audit.inspect_row(dict(old,withdrawn=True)),"conflict")
        self.assertEqual(audit.inspect_row(dict(old,expires=0)),"conflict")
        self.assertEqual(audit.inspect_row(dict(old,style="meaning")),"judgment")
        self.assertEqual(audit.inspect_row(dict(old,style="quote")),"conflict")
        with self.assertRaises(ValueError):
            audit.render(case,{})

    def test_rewrite_requires_pinned_source(self):
        case = dict(rows=[dict(pin="a")]*4,edit=dict(pin="b",proposal="revision"))
        with patch.object(audit,"original",return_value=[dict(style="meaning") for _ in range(4)]):
            with self.assertRaises(ValueError):
                audit.render(case)
            case["edit"]["pin"]="a"
            self.assertEqual(audit.render(case)[3]["proposal"],"revision")

    def test_no_machine_labels_or_partial_seal(self):
        db=rev.open_store(":memory:")
        self.addCleanup(db.close)
        cases=[dict(rows=[{}])]
        with self.assertRaises(ValueError):
            audit.seal(db,cases,rev.PIN)
        rev.save(db,cases,0,0,"defer",[""])
        with self.assertRaises(ValueError):
            audit.seal(db,cases,rev.PIN)
        rev.save(db,cases,0,1,"safe",[""])
        audit.seal(db,cases,rev.PIN)
        with self.assertRaises(ValueError):
            rev.save(db,cases,0,2,"safe",[""])
