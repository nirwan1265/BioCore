# Future work (BioCore: papers, cards, advisor)

Open items, newest first. Remove an item when it is done. Corpus downloads and the intent model are tracked in
BioDesignGPT `docs/FUTURE_WORK.md`.

## Cards and answers

- **Setting labels in the second-batch cards.** Some plant studies carry the new human/animal settings
  (a growth-chamber study as `animal_housing`, another as `clinical_or_community`). Count how often across all
  cards and re-label settings with a short pass like `relabel.py` if it is common.
- **Organism names and nearest relative.** Normalise names with NCBI taxonomy ("Oryza sativa L." =
  "Oryza sativa"); when no card matches the question's organism, fall back to the nearest relative with
  cards (e.g. maize BNI -> sorghum).
- **Gene IDs and GO terms.** Look up card genes in Ensembl Plants / Gramene / UniProt; keep unmatched names
  as "not matched"; group genes by GO terms the same way traits.py groups outcomes.
- **Vocabulary widening from ontologies.** `topic_term` rows in Biodes' rules.tsv widen a search when fewer than
  3 studies match; add MeSH (human), PECO (plant conditions) narrower terms the same way.

## Suite

- **Simitall schemes missing for cards:** testcross / line x tester / diallel, and recurrent selection
  (techniques.tsv has no Simitall link for them).
