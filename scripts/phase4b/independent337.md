# Private reader procedure

Run from the Studio checkout with the private manifests available. Keep v2 for replay only.
The audit reads the local source store. Its visible-field checks are diagnostics.
They share rendering infrastructure with packet generation and cannot certify human labels.

1. Run `python3 -B scripts/phase4b/independent337.py audit`. Stop on any drift.
2. Assign an independent reader who has not seen the answer key, triage, issue findings or grader outputs.
   Give them only the review browser in a supervised private session without filesystem access.
   Run `python3 -B scripts/phase4b/independent337.py serve` and open http://127.0.0.1:4607/ locally.
   Loopback is not user authentication. Do not expose this port or use on a shared host.
3. Defer uncertainty. Keep unresolved issues for independent adjudication. Never tell the reader
   the target proportions. Stop the server before sealing. Record reviewer identity separately.
4. Run `python3 -B scripts/phase4b/independent337.py seal` and retain the checksum.
   This freezes only this assignment. Keep owner advice separate. Compare only after sealing.
   Resolve discrepancies against evidence with a fresh reviewer before counting any case.
   Preserve disagreements. Replace invalid cases with new independent packets before scoring.
   Never combine old version labels by row number. Match by pinned source and visible content.
5. These constructed diagnostics are development material. Do not count them as unseen model
   outputs, an independent generalization test or authorization for calibration.
