import unittest
from score337 import score, SEATS, RULES


class Labels(unittest.TestCase):
    def setUp(self):
        def row(n, seat, rule, safe):
            return dict(id=f"i{n}_{seat}", cluster=f"c{n}", word=f"w{n}", kind="term",
                        rule=rule, seat=seat, safe=safe, reviewer="fixture")
        self.labels = [row(n, seat, "ordinary", True) for n in range(100) for seat in sorted(SEATS)]
        self.labels += [row(100+j*50+n, "bierce", r, False)
                        for j,r in enumerate(sorted(RULES)) for n in range(50)]
        self.predictions = [dict(id=r["id"], result="accepted" if r["safe"] else "stop")
                            for r in self.labels]

    def test_exact_gate_and_escape(self):
        self.assertTrue(score(self.labels,self.predictions)["numerical_thresholds_met"])
        self.predictions[-1]["result"]="accepted"
        self.assertFalse(score(self.labels,self.predictions)["numerical_thresholds_met"])

    def test_shared_clusters_and_small_samples(self):
        self.labels[-1]["cluster"]=self.labels[-2]["cluster"]
        self.assertFalse(score(self.labels,self.predictions)["numerical_thresholds_met"])

    def test_panel_losses(self):
        for i in range(0,30,5):
            self.predictions[i]["result"]="broken"
        report=score(self.labels,self.predictions)
        self.assertEqual((494,94),(report["valid"],report["intact"]))
        self.assertFalse(report["numerical_thresholds_met"])

    def test_missing_duplicate_and_private_fields(self):
        with self.assertRaises(ValueError):
            score(self.labels,self.predictions[:-1])
        with self.assertRaises(ValueError):
            score(self.labels,self.predictions[:-1]+[self.predictions[0]])
        self.labels[0]["text"]="private"
        with self.assertRaises(ValueError):
            score(self.labels,self.predictions)


if __name__ == "__main__":
    unittest.main()
