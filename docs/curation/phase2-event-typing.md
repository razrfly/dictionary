# Retained event nominees (#313)

The original three-row farce-v1 manifest is preserved byte for byte. Typed
Wikidata minting supports event/work/artifact endpoints without broadening the
creator classifier. Source P31 identifiers must match the requested kind; a
redirect, missing item or unsupported/mismatched type is refused.

A held concept is retyped only with a verified Wikidata identifier whose stored
source revision and stored class metadata both support the manifest kind.
Retyping and its appended classification history share the nomination
transaction. A refusal rolls both back. Dry runs perform no network or writes;
repeat execution adds neither identity nor assertion revision.

M2 consequence: the expanded event classes (military operation, war, battle,
affair and controversy) and artificial-physical-object artifact class change
classification output for those P31 records on future materialization. No bulk
replay or working-data reclassification is performed. Existing source output
fingerprints must be compared under the new policy before any later replay.

This is implementation acceptance only. No production examples were seeded or
reviewed; owner approval, deployment and the later comparison remain separate.
