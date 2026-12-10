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

## Every script, in the order it runs

### The library branch (`advisor/`)

| script | what it does |
| --- | --- |
| `retrieve.py` | Two BM25 levels (k1 = 1.2, b = 0.75): one over papers, one over the passages inside a paper. `build` makes the word index from the corpus; the advisor reuses the same tokeniser and idf at question time so a question is scored the way the corpus was. |
| `fetch_abstracts.py` | The corpus keeps methods sections only, so the outcome of a study ("what did it find") is missing. Pulls abstracts from Europe PMC. Login node: it needs the internet, compute nodes have none. |
| `paths.py` | Writes the cards. The 72B reads title + abstract + methods under a JSON schema and returns start, steps, layout, population, groups, assays, analyses, genes and outcome, each with a quote. Then code checks every quote against the paper's own text: a step whose quote is absent is dropped, an outcome whose quote fails is kept and flagged. 16 shards, `--resume` per shard. |
| `traits.py` | Matches a study's outcome to trait-ontology terms, so "dry grain yield" and "grain yield and green cob yield" land on the same trait. No trait list in the code -- the ontology files are the list. |
| `relabel.py` | Re-labels assays and analyses of old cards against the current `techniques.tsv`, for kinds that did not exist when those cards were written. Cheaper than re-carding when only the vocabulary moved. |
| `export_cards.py` | Builds the pack: each paper's last valid card, the idf, `code/advise.py`, `code/answer.py`, `code/rules.tsv`. The pack is what the Space and the cluster both read. |
| `mine_topic_terms.py` | Proposes rulebook rows from the abstracts (below). Writes nothing to `rules.tsv`. |

### Answering (`advisor/`)

| script | what it does |
| --- | --- |
| `advise.py` | The whole question-time pipeline and the report. ~1,350 lines: read, find, judge, group into routes, plan, draft, and every check. `VERSION` at the top carries the history of what each version fixed and why. |
| `answer.py` | The model backend. `Teacher.run([(system, user, schema)])` returns JSON text, schema-constrained through vLLM + xgrammar, with a per-schema token budget computed from the schema's own limits. |
| `gemini.py` | The same interface against Gemini, for the public Space. Smaller model, no GPU, no cluster. |
| `summarize_runs.py` | Reduces a run of reports to one line per question, worst first, counting only the markers the advisor writes about itself. |
| `paths.slurm` | The cluster entry point. `STEP=card` writes cards, `STEP=answer` answers questions. `CARDS` must be set or it reads one shard of sixteen. |

### The app (`app/`)

| file | what it does |
| --- | --- |
| `app.R` | The three-step page (design, simulate, analyse), the palette and the routing between steps. |
| `R/advisor.R` | The route tabs: the four lines, the warnings, the plan, and the button that hands a route's draft to Biodes. |
| `R/editor.R`, `R/population.R`, `R/replicates.R` | Editing the StudySpec by hand: factors and levels, the population, the replicate count and what the design can detect. |
| `R/sim_editor.R`, `R/teach.R`, `R/helpers.R` | The Simitall step, the explanations shown beside each field, and shared helpers. |

### The training branch (`BioDesignGPT`)

| script | what it does |
| --- | --- |
| `training/paper_questions/sample_papers.py` | Samples papers stratified by species and technique, holding four species out entirely, and writes a compact digest per paper. |
| `training/paper_questions/show_batch.py` | Prints 25 papers compactly for labelling. |
| `training/paper_questions/write_batch.py` | Merges a hand-written label file with the paper metadata into a batch. |
| `training/paper_questions/validate.py` | Checks each spec against the schema and against its own prompt (a prompt saying three reps and a spec saying four is caught). It does not check the spec against the paper. |
| `training/paper_questions/freeze_split.py` | Freezes train / dev / test so a later round cannot leak. |
| `intent/generate_*.py`, `label_teacher.py` | Generates extra questions and labels them with the 32B teacher, twice per question, forward and reversed. |
| `intent/build_sets.py`, `eval_intent.py`, `package_model.py` | Builds the training sets, scores a round, and packages the LoRA for the Space. |

## The techniques, and why each one is there

**Quote verification.** Every field on a card carries the words it came from, and code checks those words
appear in the paper. This is what makes a machine-written card usable without reading the paper, and it is
applied again at question time: a plan step is checked against the cards of its own route, and a number a step
states ("4 deg C for 7 days") is checked against the study it cites. A model that writes fluently will finish
a sentence with the values that sentence usually ends with; only the check catches it.

**Judging, not scoring.** Retrieval is a word search, which is cheap and wrong often. A model then reads each
candidate against the question and answers whether it shares the goal, covers the topic, and which parts of
the question it works on. Code decides what to do with those answers. The model judges; it never decides.

**Vocabulary in a table, never in code.** Organism names, topic synonyms, assay kinds, the times that are
growing conditions -- all rows in `rules.tsv`, read by both Biodes and the advisor. A new word is a row, not a
commit. This is also why the organism a question searches does not depend on how the reader phrased it.

**Mining the corpus for its own vocabulary.** `mine_topic_terms.py` has two modes. *expand* takes a head
already in the table, finds the abstracts mentioning it, and reports phrases far commoner there than in the
corpus at large -- that ratio is the lift. *alias* mines the abbreviation a paper introduces and then uses
("southern corn rust (SCR)"), which is the name no user would ever type. Filler words are taken from the
corpus's own frequencies rather than a stopword list, since what counts as filler differs between fields.
Both only propose; a synonym nobody checked widens every search that touches its head.

**Saying what is missing.** A route reports when the papers recorded almost none of its design, when no study
on it works on a part of the question another route covers, when its studies used material different from the
person's, and which design fields Biodes will fill with defaults. The alternative is a route that looks like
every other route and is mostly invention.

**Judging routes against each other, not alone.** Whether routes are stages of one study or alternatives to
pick between is decided by asking whether one route's readout is the next one's material. Alternatives are
never offered as a programme, because splitting one budget across competing designs underpowers all of them.

**A hundred questions, not one.** Every rule is checked against the same 100-question set, and runs are
compared by their marker totals. Three rules written this session looked correct and did nothing: one helped
only questions that did not need it, one was silently cancelled by a filter, one fired on the wrong column.
A single question would have shown none of it.

## What is not done

- The corpus is a plant-genomics library. Of 100 test questions, plants found studies 35 times out of 50;
  animals and bench, 21 out of 50. More papers for those, or say so in the interface.
- About 90% of the steps BioCore invents are on questions where it found nothing at all. It still asks the
  model for a plan when there is no evidence to write one from.
- Run-to-run drift: the same question read twice can keep different studies.
- Power and cost are not modelled, so the advisor cannot say which of several routes a given budget can afford.
- Biopaint is unfinished.
