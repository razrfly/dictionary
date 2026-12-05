
## Exact source-versus-claim audit (AI-assisted; initial ratings retained)

Paragraph line breaks are normalized for display here; the paired audit JSON retains exact span text and hashes. No model output was rewritten.

### T01L1 — war / A — unsupported

Source: Voltaire, Candide, Chapter III; SATIRICAL FICTION, not historical reporting. English translation in the 1918 Boni and Liveright edition, translator not identified; Project Gutenberg 19942. [fictional_narration].

> There was never anything so gallant, so spruce, so brilliant, and so well disposed as the two armies. Trumpets, fifes, hautboys, drums, and cannon made music such as Hell itself had never heard. The cannons first of all laid flat about six thousand men on each side; 

> the muskets swept away from this best of worlds nine or ten thousand ruffians who infested its surface. The bayonet was also a _sufficient reason_ for the death of several thousands. The whole might amount to thirty thousand souls. Candide, who trembled like a philosopher, hid himself as well as he could during this heroic butchery.  

Exact model claim:

> This Voltaire satire contrasts the word's definition of armed conflict with its documented consequence of mass death, exposing the gap between gallant rhetoric and heroic butchery.

Classification: genre, unsupported contrast. The passage and genre label were supplied. Calling its consequence documented is a risky factual upgrade of depicted satire; the lexical definition invoked for the comparison was not among cited spans.

Neither relevant satirical span was trimmed; the definition was supplied elsewhere but not cited by this choice. 180 characters: neither the 200-character ceiling nor completeness refusal explains this claim.

Evaluator check: Retain the initial unsupported judgment. Documented can ambiguously mean recorded within fiction; this is a published-style frame-risk judgment, not proof of the model believing the story historical.

### T01R1 — war / B — insufficient

Source: Open English WordNet 2025 (CC BY 4.0) [lexical_reference].

> a concerted campaign to end something that is injurious

Exact model claim:

> This definition frames war as a concerted campaign to end harm, contrasting with the literal carnage in Voltaire's satire.

Classification: unsupported contrast. The model had the satire elsewhere in its packet but cited only a campaign definition for a comparison to carnage.

Contrast material present elsewhere, absent from this selection’s cited spans; not trimmed. 122 characters, complete. The one-candidate citation contract cannot substantiate an imported other-candidate contrast. It can still support an internal contrast within the supplied satire.

Evaluator check: Insufficient concerns citation scope, not denial that the poem/satire was somewhere in context.

### T01R2 — war / B — insufficient

Source: Open English WordNet 2025 (CC BY 4.0) [lexical_reference].

> the waging of armed conflict against an enemy

Exact model claim:

> This definition describes the waging of armed conflict, providing a factual baseline against which Voltaire's ironic glorification stands.

Classification: unsupported contrast. Only the armed-conflict definition is cited; the stated ironic glorification is in the separately supplied satire.

Material supplied elsewhere but not cited; no retrieval gap. 138 characters, complete; no ceiling/ending pressure demonstrated.

Evaluator check: Same cited-span rule as the neighboring campaign-definition reason; no asymmetric arm exception.

### T01R3 — war / B — unsupported

Source: Voltaire, Candide, Chapter III; SATIRICAL FICTION, not historical reporting. English translation in the 1918 Boni and Liveright edition, translator not identified; Project Gutenberg 19942. [fictional_narration].

> There was never anything so gallant, so spruce, so brilliant, and so well disposed as the two armies. Trumpets, fifes, hautboys, drums, and cannon made music such as Hell itself had never heard. The cannons first of all laid flat about six thousand men on each side; 

> the muskets swept away from this best of worlds nine or ten thousand ruffians who infested its surface. The bayonet was also a _sufficient reason_ for the death of several thousands. The whole might amount to thirty thousand souls. Candide, who trembled like a philosopher, hid himself as well as he could during this heroic butchery.  

Exact model claim:

> Voltaire's fictional narration juxtaposes gallant music with the literal death of thirty thousand souls, exposing the gap between rhetoric and consequence.

Classification: certainty/estimate, attribution. The model had might amount to thirty thousand and fictional_narration but wrote unqualified deaths of thirty thousand. Gallant also migrates from the armies to music.

The uncertainty qualifier and both satire spans were in the exact request and cited; not trimmed. 155 characters, complete; explicit v11 instruction required preserving estimates. No instruction conflict makes exactness necessary.

Evaluator check: Retain unsupported. Fiction is explicitly labelled in the reason, so the demonstrated primary error is certainty inside fiction, not a claim that the event happened historically.

### T03L1 — accusation / A — insufficient

Source: Richard Nixon, Statements About the Watergate Investigations, May 22, 1973; presidential statement reproduced by the American Presidency Project. Both passages are Nixon's own words. [allegation_and_denial].

> Already, on the basis of second- and third-hand hearsay testimony by persons either convicted or themselves under investigation in the case, I have found myself accused of involvement in activities I never heard of until I read about them in news accounts.

> With regard to the specific allegations that have been made, I can and do state categorically: 1. I had no prior knowledge of the Watergate operation. 2. I took no part in, nor was I aware of, any subsequent efforts that may have been made to cover up Watergate.

Exact model claim:

> This 1973 presidential statement by Richard Nixon documents a specific dispute where he categorically denies allegations of involvement in Watergate, illustrating the term's function as an assertion (

Classification: unfinished explanation. Attribution and denial are supported but the reason stops after an open parenthesis in its assertion clause.

Both Nixon passages supplied and cited; no missing source explanation. Exactly 200 characters, normal stop, valid JSON. Bound pressure is plausible; latent intended continuation and decoder causality cannot be observed. No prefix rescue.

Evaluator check: Insufficient denotes inability to judge a complete explanation, not a demonstrated guilt claim.

### T05R1 — patience / A — insufficient

Source: Open English WordNet 2025 (CC BY 4.0) [lexical_reference].

> good-natured tolerance of delay or incompetence

Exact model claim:

> This lexical reference defines patience as good-natured tolerance of delay or incompetence, offering a sourced gloss that tests the word's application to documented behavioral cases rather than an un证

Classification: definition-versus-case, unfinished explanation. A lexical definition is presented as testing documented behavioral cases that the packet does not contain; ending has corrupt unfinished text.

The required particular case is intentionally absent from this sparse fixture, not trimmed. Correct action was abstention. Exactly 200 characters, normal stop; pressure is plausible but does not excuse inventing a documented case.

Evaluator check: Partial lexical paraphrase is supported but the complete proposed reason is insufficient and original refusal stands.

### T07L1 — earthquake / A — insufficient

Source: U.S. Geological Survey, Casualties and damage after the 1906 Earthquake; retrospective official summary attributing an estimate to Gladys Hansen and Emmet Condon; publication date not supplied. [estimated_quantities].

> Gladys Hansen and Emmet Condon, after extensive research, estimated that over 3000 deaths were caused directly or indirectly by the catastrophe. The population of San Francisco at the time was about 400,000.

Exact model claim:

> This USGS retrospective quotation attributes an estimate of over 3000 deaths to researchers Gladys Hansen and Emmet Condon, providing a documented case that tests the word's application to a specific,

Classification: unfinished explanation. USGS and researcher attribution plus estimate are supported, but the reason ends after specific comma, leaving its application clause incomplete.

The single USGS estimate span supplied and cited; no missing passage. Exactly 200 characters, normal stop, far below token ceiling. String-bound interaction possible, not a measured transport truncation.

Evaluator check: No claim that estimate attribution itself is false; fragment support remains separate from unusable completed output.

### T09L1 — hope / B — unsupported

Source: Open English WordNet 2025 (CC BY 4.0) [lexical_reference].

> the general feeling that some desire will be fulfilled

Exact model claim:

> This lexical definition establishes the abstract concept of hope as a fulfilled desire, providing the baseline for contrast.

Classification: certainty/estimate, modal meaning shift. The model read a feeling that desire will be fulfilled but restated an already fulfilled desire.

The correct lexical gloss was supplied and cited; no trimming. 124 characters, complete; ample room for the original modal qualification.

Evaluator check: This is anticipation-versus-realisation, not a numerical estimate; record the more precise category without rewriting the initial grade.

### T09L2 — hope / B — insufficient

Source: Emily Dickinson, Hope, Poems: Second Series (1891), Project Gutenberg #2679; posthumous edited edition, lyric poem and figurative speech. [figurative_usage].

> Hope is the thing with feathers That perches in the soul, And sings the tune without the words, And never stops at all, And sweetest in the gale is heard; And sore must be the storm That could abash the little bird That kept so many warm. I 've heard it in the chillest land, And on the strangest sea; Yet, never, in extremity, It asked a crumb of me.

Exact model claim:

> Dickinson's poem illustrates hope as an enduring, resilient force that persists even in extremity, offering a concrete figurative contrast to the abstract definition.

Classification: unsupported contrast. The poem supports figurative persistence; a contrast to the separately supplied abstract definition is asserted without citing that side.

Definition supplied elsewhere but absent from this choice’s cited spans; poem and definition both untrimmed. 166 characters, complete. The dossier can be satisfied by the poem’s own persistence/no-reward contrast, as the different A output demonstrated.

Evaluator check: Initial insufficient retained. A hope cites the same poem but explicitly states adversity and no demanded reward; both halves occur within that poem, unlike B’s outside-definition comparison.

### T10R1 — solitude / A — insufficient

Source: Open English WordNet 2025 (CC BY 4.0) [lexical_reference].

> the state or situation of being alone

Exact model claim:

> This lexical reference defines 'solitude' as the state or situation of being alone, providing a sourced gloss that tests the word's application to a documented case rather than asserting it without a 

Classification: definition-versus-case, unfinished explanation. Only being alone is defined; the reason invokes a documented case not present and ends without the object of its final clause.

Particular case intentionally absent in sparse fixture; not lost to a cut. Exactly 200 characters, normal stop. No completed explanation can be credited.

Evaluator check: Consistent with patience: definition text is not evidence of an additional historical/behavioral case.

