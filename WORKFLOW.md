# How BioCore is built, end to end

The user-facing description is in [README.md](README.md). This is the builder's map: every piece, what feeds
what, and which document holds the commands. Exact commands live in
[advisor/README.md](advisor/README.md#runbook-papers-to-a-live-advisor) (steps 01-13) and are not repeated here.

## Where things live

| | what is in it |
| --- | --- |
| `nirwan1265/BioCore` (this repo) | the advisor pipeline (`advisor/`), the Shiny app (`app/`), the Hugging Face Space (`advisor_space/`) |
| `nirwan1265/BioDesignGPT` | the rulebook (`inst/agent/rules.tsv`), the paper questions and the two fine-tuned models |
| HF dataset `nirwan1265/biodes-advisor-cards` | the pack the advisor actually reads: cards, word index, `code/advise.py`, `code/rules.tsv` |
| HF Space `nirwan1265/biocore-advisor` | the public trial advisor (Gemini) |
| HF `nirwan1265/biodes-intent` | the intent model, served to the app |
| Posit Connect Cloud | the BioCore app |
| cluster `$BASE/advisor_index`, `$BASE/advisor_runs` | corpus, cards, and the output of every cluster run |

**The Space reads the pack, not this repo.** A fix pushed to git changes nothing until the pack is uploaded
(step 08). Every report prints the advisor version and the pack version on its first line; when they disagree,
that is the reason.

## Two branches off the same papers

Published methods sections feed two pipelines that share nothing downstream. Confusing them wastes days.

```
                         published papers (methods + abstract)
                                       |
            +--------------------------+--------------------------+
            |                                                     |
     THE LIBRARY                                            THE TRAINING SET
     one card per paper, machine-written,                   one question per paper, hand-written,
     every quote checked against the paper                  with the design the paper used as the answer
            |                                                     |
     the advisor reads cards with an                        fine-tunes the intent model and the
     off-the-shelf model (Qwen 72B, or                      prompt tagger, which live inside Biodes
     Gemini on the public Space)                            and read the user's sentence
            |                                                     |
            +--------------------------+--------------------------+
                                       |
                        the app: routes -> Biodes -> Simitall -> Bioana
```

Nothing in the library branch trains anything. Nothing in the training branch is consulted at question time.

## The library branch (steps 01-08)

```
search and download  ->  relevance screen  ->  word index  ->  abstracts
         |                                                         |
         +------------------------- cards ------------------------+
                                      |
                        export the pack  ->  upload  ->  Space / cluster
```

A **card** is one paper's study path: what it started with, its method steps, its layout, population, groups,
assays, analyses, genes and result. The 72B writes it from the title, abstract and methods; code then checks
every quote against the paper's own text. A step whose quote is not in the paper is dropped; a result whose
quote fails is kept and flagged. That check is the reason a card can be trusted without reading the paper.

Current: ~54,000 cards from ~86,000 abstracts. Cards are v4 (`groups` added: what a study compared, how many
units per group, what one unit is -- the only design a bench or animal study usually records).

## The vocabulary (`rules.tsv`, in BioDesignGPT)

A table of about 2,500 hand-written rows read by both Biodes and the advisor. It is the only place
subject-matter words belong; none are written into code.

| category | rows | used for |
| --- | --- | --- |
| `topic_term` | 946 | the words papers use for a topic a user asks about in their own words |
| `organism` | 735 | resolving "maize", "corn" or "rat" to the canonical name, which decides the search pool |
| `assay`, `outcome`, `factor`, `unit`, ... | the rest | Biodes reading a sentence |
| `time_condition` | 3 | times that are a growing condition, not a sampling time (a photoperiod, an age) |

The table decides what a question can reach. "Cold susceptibility" found nothing until it knew that papers say
"cold tolerance". Step 10 mines candidate rows out of the abstracts; they are proposals, added by hand.

## What happens when someone asks a question

```
question -> read it -> find and judge studies -> group into routes -> plan, draft, checks -> answer
```

- **read**: organism, objective, main topic, the other aspects asked for, the material the person says they
  have. The organism is resolved through the rulebook, so the pool does not depend on the model's phrasing.
- **find**: a word search over the cards. A candidate must hold every word of the topic, of a search term, or
  of one of the rulebook's names for the topic.
- **judge**: a model reads each candidate card against the question and answers three things -- same goal,
  covers the topic, and which parts of the question it works on. The last answer is what later lets a route
  say "no study here works on the GWAS part".
- **routes**: kept studies grouped by what kind of study they are. Each route gets four lines (what is varied,
  what it is run on, how it is measured, what is read out), a plan whose every step cites a paper or is marked
  as BioCore's own, a design draft for Biodes, and warnings.
- **checks**: a step is verified against its own route's cards; numbers a step states are verified against the
  study it cites; a route says when the papers recorded almost none of its design, when it misses a part of
  the question, and when its studies used different material from the person's.

## The app

`BioCore` (Shiny, Posit) shows the routes as tabs. A route hands its design draft to **Biodes**, which turns a
sentence plus that draft into a real design -- randomised layout, replicate count, experimental unit,
statistical model, sample sheet. **Simitall** then simulates data for that design with known effects planted
in it, and **Bioana** analyses that data and scores what it recovered. The point of the chain: before planting
anything, you can see whether the design could have found the effect you are looking for.

## The training branch

- `training/paper_questions/` -- 8,200 papers read, **4,595** given a question written as a researcher would
  ask it plus `spec`, the design the paper actually used, and `ask`, the fields the question deliberately
  leaves out. 3,605 were skipped, each with a reason (methods paper, no design to ask about, meta-analysis).
  Split train 2,896 / dev 328 / test 764 plus four held-out sets.
- `intent/` -- Qwen2.5-1.5B + LoRA, reads the analysis goal. Round 3 served.
- `training/` -- the prompt tagger, tags organism, counts, units, factors and levels. Round 5b.

**Known weakness, worth fixing before another round:** the gold specs were checked against the schema and
against the prompt, never against the paper. The accuracy figures measure agreement with one reading of a
compressed digest, and errors correlate with the model being graded. A small test set written by someone who
read the papers would calibrate everything else.

## Testing

`advisor/questions/night_100.txt` -- 100 questions over plants, animals, bench, clinical, microbes, method
development and deliberately vague asks. `advisor/summarize_runs.py` reduces a run to one line per question,
worst first, counting only the markers the advisor writes about itself. Steps 11 and 12.

One question tells you nothing about a rule you just wrote. Three rules written this way looked right and did
nothing, and the hundred is what showed it.

## What is not done

- The corpus is a plant-genomics library. Of 100 test questions, plants found studies 35 times out of 50;
  animals and bench, 21 out of 50. More papers for those, or say so in the interface.
- About 90% of the steps BioCore invents are on questions where it found nothing at all. It still asks the
  model for a plan when there is no evidence to write one from.
- Run-to-run drift: the same question read twice can keep different studies.
- Power and cost are not modelled, so the advisor cannot say which of several routes a given budget can afford.
- Biopaint is unfinished.
