"""Answer planning questions from study paths (paths.py cards): matched on what the researcher wants to achieve.

For each question:
  1. read   the 72B reads the question: organism, objective (the same list as the cards: develop_variety,
            find_genes, test_treatment, ...), topics, and the specific thing asked (e.g. 'timing of N application');
  2. find   cards ranked by their words (topic, start, steps, outcome) against the question's words;
  3. judge  for each of the top cards the 72B says whether the study has the same objective, which of the
            question's topics it covers (from the question's own list), and whether it addresses the specific
            thing asked; only same-objective cards that cover a topic are kept;
  4. group  kept cards are grouped by approach and outcome direction, so agreeing studies are counted together
            ('treatment trial, yield increased: 3 studies');
  5. plan   the 72B writes 'for your case' steps from the kept cards; each step names the cards it comes from,
            and a judge checks that the named card has that step: steps without one are BioCore's suggestion.
Each path is shown whole, from its one paper, with its checked quotes; nothing is assembled across papers except
in the plan, where every borrowed step names its paper. If no card has the question's objective, the answer says
so and lists the closest cards with other objectives as such.
    python advisor/advise.py --paths PATHS.jsonl --index INDEX_DIR --questions FILE --out-root RUNS --job-id ID
Writes RUNS/paths_<questions>_<ID>/ (report.md, review.tsv, answers.jsonl, summary.json); never overwrites.
"""
import argparse, json, math, os, re, sys, time
from collections import Counter
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import answer, gemini, retrieve, traits  # noqa: E402
import paths  # noqa: E402
from paths import OBJECTIVES, VALUES  # noqa: E402

VERSION = "paths_v4.36"  # v4.36: a measure answered with a list gives its first quantity. Across 42,393 v5 cards 8.1% were lists ("gas exchange, photochemical efficiency, relative water..."), which reach Simitall as the name of the trait to simulate; the prompt saying "one quantity" did not stop it and the 60-character cap only hid it, since a clipped list cannot exceed 70. The 0.5% with Chinese characters are the same fault: every one was a list that ran out of room and switched script to fit more in. A comma inside a number or a chemical name does not split ("1,3-propanediol content" is one measure). v4.35: the draft carries analysis.goals and analysis.primary_goal, read off the analyses the route's own studies ran. The goal decides what Simitall plants as truth and which engine Bioana fits, and techniques.tsv already mapped the cards' analysis vocabulary onto the 18 ids in Biodes' analysis_goals.json -- the two lists are the same names. Nothing was sent, so every spec fell back to the treatment_effect default, including the 34% of cards that record differential_abundance. v4.34: route_sim filtered assays and analyses on an x["verified"] flag they never carry -- verify_techniques DROPS an assay whose quote is not in the paper, and keeps-and-marks only layout, population and groups. So every assay on every one of 53,981 cards was discarded and nothing ever asked for an assay simulator; count_routes.py over the corpus returned population rows only, which is how it was found. The rnaseq route had only ever fired on a hand-written fixture. v4.33: the draft carries the organism. simitall keys its genome table -- chromosome count and cM map, inst/suite/organisms.tsv -- on spec$organism, and a spec that arrived without one fell back to a generic 5-chromosome 100 kb genome, so a tef question was mapped on a genome that is not tef. The question's own word wins; when it named none, the study that decides the route's organism names it too. rules.tsv also gains Eragrostis tef, which 735 organism rows did not have. v4.32: a route whose studies worked with structured germplasm whose size they recorded now carries it as a design factor, named as simitall recognises it (techniques.tsv genotype_factor: line, accession, family). Without one, every genetics route the spec matched was answered "needs_genotype_factor" and no genotypes were simulated at all. The count is carried and Biodes names the levels; a card that records no size gives no factor, and a group size ("8 mice per group") is not a count of germplasm. v4.31: the draft now carries the simulators a route's studies ask for -- the assays and analyses the cards name, and the structure of the material -- mapped by techniques.tsv onto the words simitall's simulators.tsv matches on (assays, population.mating). None of it was sent before, so every genetics and assay route stayed off and a question about genes for nutrient uptake was simulated as one continuous trait on 8 plants. v4.30: with no organism named the draft was open to every species, so a piglet weaning study gave its timepoints to a plant root experiment; the best-fitting study on the route now sets its organism. A clipped measure is no longer offered as the response either. v4.29: a measure or assay the model answered with a sentence comes back clipped mid-word by the schema's 80-character limit ("...and content were qu"); those are left out of the four lines, where they told a reader nothing and crowded out the real names. v4.28: the rulebook's names for a topic also admit a candidate, not only the words the question used: a question on "cold susceptibility" had to find both words and so rejected the maize papers that say "cold tolerance", reaching them only through the widening pass. v4.27: the question's organism is resolved through the rulebook's 735 organism rows, so "maize", "corn" and a reader that returns ["maize", ""] all search the same papers (one run searched 593 of 2543 maize papers and answered badly), and short names like "rat" are no longer dropped. v4.26: with no study and no organism named, the method templates carry one worked example between them rather than one route each -- a question about a diagnostic test was getting three routes and fifteen steps BioCore had written itself, out of maize papers. v4.25: the question is read for the material the person already has (300 accessions are a panel, 97 lines a RIL set) and a route whose studies all worked with something else says so; and with no study on the question, a worked example comes only from templates on the same organism, not from three strangers. v4.24: a question with no study behind it gets one worked example from the method templates instead of three routes of them (a hundred-question run found one with no evidence, three routes and seventeen steps BioCore had written itself); and a number the person gave in their own question is no longer flagged as invented. v4.23: a number a plan step states with a unit is checked against the study it cites and flagged when that study never gave it (a written step can finish "cold treatment" with 4 deg C for 7 days where the paper said 5 deg C and no duration); and a route that ties the last shown one on fit is no longer cut by the three-route cap for having fewer papers, which was losing a mapping population the question asked for. v4.22: the design draft is read from the studies the route's own plan cites, before the ones that merely cover more of the question's topics, so a route no longer prints a layout and a unit that contradict its own steps a line above them. v4.21: a route says when no study on it works on a part of the question (GWAS, mapping population) that another route's studies do, and sinks below the routes that can answer it; read from the aspect coverage the judge already recorded per card, so no word of the question is matched against a paper. v4.20: a plan step may only cite paths of its own route (a step was citing a study listed under another route, which that route's own tab never shows); how long the material was grown, and its age in days, are conditions rather than sampling times (rules.tsv time_condition). v4.19: a route says when the papers recorded almost none of its design (fewer than two of the four lines, no unit/replicates/layout, or no step of its own that is not optional) and sorts after the fuller ones, so a route that is nearly all Biodes defaults is not read as the equal of one built from a whole design. v4.18: method templates (studies of another topic) no longer donate biology to a route's four lines, only method, so "what is read out" stopped answering a cold question with kernel row number; a time inside a growing condition is not a sampling time (rules.tsv time_condition: a photoperiod is how the material was grown), which also lets the real duration in the same sentence through; cards show the groups they compared. v4.17: routes are judged stages of one study (one route's readout is the next one's material, shown in order with the gate each stage has to clear) or alternatives to pick between, so nothing invites running competing designs in parallel on one budget. v4.16: each route opens with the four things a design settles -- what is varied, what it is run on, how it is measured, what is read out -- read off that route's own cards (groups, population, assays, outcome), one contrast per study, with any of the four no card supports left out. v4.15: a plan step the model attributed to the wrong path is checked against the route's other paths before being called BioCore's own suggestion, so a real step keeps the paper that has it. v4.14: widening names only the terms this organism's own papers use, so a plant question no longer reports animal wording (cold -> shivering response) it could never have matched. v4.13: a question that fits none of the objectives (what should I measure, which phenotypes go with this assay) no longer requires cards to share an objective no card can have: the main topic carries the answer. v4.12: reads cards v4 "groups" (what a study compared, how many units per group, what one unit is), which is the only design a bench or animal study records. v4.11: each route says which design fields no study of it states, since Biodes falls back to its own defaults for those and two silent routes otherwise produce the same design. v4.10: a list of times carries its unit once at the end ("0, 24 and 48 h"), so every time in it is read, not only the last pair. v4.9: only studies on the question's own organism fill the design draft (a cow trial no longer tells a mouse question its unit is a cow), and a sampling time is marked a time factor, not a treatment. v4.8: the draft also reads the experimental unit, the measured unit and the replicate count from the steps when no card states them, each checked against its path. v4.7: a start whose quote is not in the paper is left out instead of flagged; every model-written line cleaned of stray script; the draft reads studies best-fitting first and falls back to the recorded population for the experimental unit
# methods steps); one plan per route (approach); plan steps must carry a concrete value; questions asking for a number
# get the numbers the studies report, with checked quotes. v3: main topic required; groups by approach and direction; the plan uses method templates. Was v2: templates shown
READ_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["organism", "objective", "also_objective", "main_topic", "search_terms", "aspects", "specific", "asks_for_value", "material"],
               "properties": {"organism": {"type": "array", "maxItems": 3, "items": {"type": "string", "maxLength": 40}},
                              "objective": {"enum": OBJECTIVES},
                              "also_objective": {"enum": OBJECTIVES + ["none"]},
                              "search_terms": {"type": "array", "maxItems": 6, "items": {"type": "string", "maxLength": 40}},
                              "main_topic": {"type": "string", "maxLength": 40},
                              "aspects": {"type": "array", "maxItems": 2, "items": {"type": "string", "maxLength": 40}},
                              "specific": {"type": "string", "maxLength": 120},
                              "asks_for_value": {"type": "boolean"},
                              "material": {"enum": VALUES["population"] + ["not_stated"]}}}
READ_SYSTEM = (
    "Read a researcher's planning question. organism: common and Latin names (empty if none). objective: what they "
    "want to achieve: develop_variety (breed or select an improved line, hybrid or variety), find_genes (map or "
    "identify genes or loci), test_treatment (effect of a treatment, rate, timing or management), compare_genotypes, "
    "natural_variation (observe existing variation, no treatments applied), mechanism (how a gene, protein, binding "
    "or pathway works), method_development, other. Growing or treating material under conditions the researcher sets "
    "(e.g. sufficient vs deficient supply) is test_treatment or mechanism, not natural_variation. also_objective: a "
    "second objective the question equally fits, or none. main_topic: the one factor or trait the question is about (e.g. "
    "nitrogen, low-nitrogen tolerance, grain nitrogen), never a method or a generic word like genes or proteins. "
    "search_terms: other names papers use for the main topic itself, when the question uses everyday words or one of "
    "several names: technical terms, synonyms, or the specific conditions or traits it covers (e.g. 'heart attack' -> "
    "myocardial infarction; 'stunted plants' -> reduced plant height, growth inhibition); up to six short phrases; "
    "never a method, technique or goal (those are aspects or the objective); empty if the main topic is already the "
    "usual term. "
    "aspects: up to two other things it asks about (a method, a tissue, a gene, a stage), or empty. specific: the precise thing asked, in a few words (e.g. 'timing of nitrogen "
    "application', 'promoter of NRT1', 'breeding scheme for low-N tolerance'). asks_for_value: the question asks for a "
    "number (an amount, rate, dose, time, size or count), e.g. 'how much', 'what rate', 'how many'. "
    "material: the plants, animals, lines or people the person says they already have, as one of the listed kinds "
    "("
    "'300 accessions' or 'a diversity panel' is diversity_panel, '97 RILs' is ril, 'an F2' is f2, 'knockout and "
    "wild type lines' is inbred_strains, 'patients' or 'donors' is human_participants"
    "); not_stated when the question does not say what they have.")


def judge_schema(aspects):
    return {"type": "object", "additionalProperties": False,
            "required": ["same_objective", "covers_main_topic", "topic_quote", "covers_aspects", "answers_specific"],
            "properties": {"same_objective": {"type": "boolean"}, "covers_main_topic": {"type": "boolean"},
                           "topic_quote": {"type": "string", "maxLength": 120},
                           "covers_aspects": {"type": "array", "maxItems": max(1, len(aspects)), "items": {"enum": list(aspects) or ["(none)"]}},
                           "answers_specific": {"type": "boolean"}}}


JUDGE_SYSTEM = (
    "You compare a published study's path with a researcher's question. same_objective: the study set out to do "
    "the same kind of thing (its objective matches the question's objective). covers_main_topic: the study itself "
    "varies, measures or maps the question's main topic (the same thing, not merely related: drought tolerance is "
    "not nitrogen-use efficiency), judged from the study's title, topic, start and result, never from a methods step: "
    "a reagent, solvent, tool or storage named in a step is not the topic. topic_quote: the exact words of the title, "
    "topic, start or result that show the main topic (empty if none). covers_aspects: which of the question's aspects the study also works on. "
    "answers_specific: the study addresses the specific thing asked (e.g. it varies timing when timing is asked, not "
    "only rate).")
PLAN_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["steps", "decide"],
               "properties": {"steps": {"type": "array", "maxItems": 8, "items": {
                   "type": "object", "additionalProperties": False, "required": ["step", "from"],
                   "properties": {"step": {"type": "string", "maxLength": 250},
                                  "from": {"type": "array", "maxItems": 3, "items": {"type": "string", "pattern": "[ST][0-9]+"}}}}},
                   "decide": {"type": "array", "maxItems": 6, "items": {"type": "string", "maxLength": 160}}}}
PLAN_SYSTEM = (
    "You plan one route of an experiment for a researcher from published study paths of that route (one approach): "
    "S1, S2, ... are studies on their topic; "
    "T1, T2, ... are method templates, studies with the same objective on another topic, whose scheme (crossing, "
    "selection, testers, layout, replication) may be reused but whose material and treatments belong to another "
    "topic. steps: the plan for their question by this route, in order, from starting material to what is measured; "
    "every step states concrete values taken from the paths (materials, rates or doses, timings, number of lines or "
    "individuals, layout, replicates, plot or pot size, what is measured and when), never a heading such as "
    "'Experimental design' or 'Site selection'; for each step list in 'from' the paths it comes from (empty when it is "
    "your own idea). Never move a material or treatment "
    "from a study of another topic into the plan. decide: what the researcher must "
    "settle, one short phrase each.")
STEP_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["in_path", "has_value", "serves_question"],
               "properties": {"in_path": {"type": "boolean"}, "has_value": {"type": "boolean"}, "serves_question": {"type": "boolean"}}}
STEP_SYSTEM = ("in_path: does the study path below contain this plan step (the same material, treatment, method or "
               "measurement)? has_value: does the step itself state something concrete to do (a material, amount, rate, "
               "time, number, layout or measurement), rather than only naming a stage such as 'experimental design'? "
               "serves_question: is the step needed for the researcher's question, rather than only for the cited "
               "study's own aim (e.g. a measurement of something the question does not ask about)?")
RELATION_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["feeds", "why", "gate"],
                   "properties": {"feeds": {"type": "boolean"}, "why": {"type": "string", "maxLength": 200},
                                  "gate": {"type": "string", "maxLength": 200}}}
RELATION_SYSTEM = ("Two routes proposed for the same research question, each given as what it varies, what it is run "
                   "on, how it is measured and what it reads out. feeds: does the FIRST route's readout become the "
                   "material the SECOND is run on, or the thing the SECOND varies, so that the second can only be run "
                   "after the first? Answer false when both read out the same kind of thing by different means: those "
                   "are alternatives the researcher picks between, not stages. why: one sentence naming which readout "
                   "becomes which input. gate: one sentence saying what the first route must produce for the second to "
                   "be worth running at all.")
VALUE_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["values"],
                "properties": {"values": {"type": "array", "maxItems": 10, "items": {
                    "type": "object", "additionalProperties": False, "required": ["path", "value", "quote"],
                    "properties": {"path": {"type": "string", "pattern": "S[0-9]+"}, "value": {"type": "string", "maxLength": 120},
                                   "quote": {"type": "string", "maxLength": 200}}}}}}
VALUE_SYSTEM = ("A researcher asks for a number. From the study paths below, list the values each study reports that answer "
                "it (e.g. the best rate, the dose without loss, the number of plants), with the path id and the exact "
                "words of the path that give it. Only values written in the paths; empty if none.")


_CITED = {"from": {"type": "string", "pattern": "[ST][0-9]+"}, "quote": {"type": "string", "maxLength": 250}}
# one design field read from a path's own words, checked against that path like any quote
_FIELD = {"type": "object", "additionalProperties": False, "required": ["value", "from", "quote"],
          "properties": {"value": {"type": "string", "maxLength": 60}, **_CITED}}
DRAFT_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["factors"],
                "properties": {"factors": {"type": "array", "maxItems": 3, "items": {
                    "type": "object", "additionalProperties": False, "required": ["name", "levels", "from", "quote"],
                    "properties": {"name": {"type": "string", "maxLength": 40},
                                   "levels": {"type": "array", "minItems": 2, "maxItems": 8, "items": {"type": "string", "maxLength": 40}},
                                   **_CITED}}},
                    "experimental_unit": _FIELD, "measurement_unit": _FIELD, "replicates": _FIELD}}
DRAFT_SYSTEM = ("From the study paths of one route, read the design a researcher would run to answer the question.\n"
                "factors: what they would vary, each with its levels as the studies used them (e.g. nitrogen rate: 0, "
                "150, 225, 300 kg/ha; genotype: wild type, knockout; treatment: inoculated, mock). A comparison of a "
                "mutant, edited or transgenic line against a wild type or untreated control is a factor; so is a "
                "comparison of patients against healthy controls. At most 3 factors; empty if none.\n"
                "experimental_unit: the one thing a level is applied to on its own, in the studies' own word for it "
                "(a plot, a pot, a mouse, a cage, a dam, a patient, a well, a flask).\n"
                "measurement_unit: what each measurement is taken from, when the studies measure something smaller "
                "than the experimental unit (a leaf, a pup, a cell, a biopsy); leave out when it is the same thing.\n"
                "replicates: how many experimental units each level got, as a bare number ('6' from 'six mice per "
                "group').\n"
                "Every one of these needs the path it comes from and that path's exact words. Read only what the "
                "paths write; leave a field out rather than guess it.")
NUM = {w: str(i) for i, w in enumerate("zero one two three four five six seven eight nine ten eleven twelve".split())}


def first_number(text):
    """The first whole number in a replication phrase ('three replicates' -> 3, '4 blocks' -> 4), else None."""
    for w in re.findall(r"[A-Za-z]+|\d+", text or ""):
        n = int(w) if w.isdigit() else int(NUM[w.lower()]) if w.lower() in NUM else None
        if n is not None and 1 < n <= 50:
            return n
    return None


_TU = r"h|hr|hrs|hours?|days?|weeks?|months?"
# a staged age (D8.5, E14, PND21), then a list or range that carries its unit once at the end ("0, 24 and 48 h",
# "7 and 14 days", "2 to 6 weeks"), then a single time. Nothing here is particular to a topic: the same pattern
# reads a mouse gestation day, an RNA-seq time course and a drought trial.
TIME_RE = re.compile(r"\b(?:(?:E|D|P|GD|PND)\s?(\d+(?:\.\d+)?)\b"
                     r"|(\d+(?:\.\d+)?(?:\s*(?:,|and|or|to|-|\u2013)\s*\d+(?:\.\d+)?)+)\s*(" + _TU + r")\b"
                     r"|(\d+(?:\.\d+)?)\s*(" + _TU + r")\b)", re.I)
TIME_UNIT = {"h": "h", "hr": "h", "hrs": "h", "hour": "h", "hours": "h", "day": "day", "days": "day",
             "week": "week", "weeks": "week", "month": "month", "months": "month"}


_CONDITION_RE = None


def condition_spans(text):
    """Where a sentence states a growing condition that contains times (a photoperiod, a light:dark cycle). The
    patterns are rules.tsv rows of category time_condition, never words in this file, so the vocabulary grows in
    the rulebook with every other term. No rulebook means no spans, and times read as they did before."""
    global _CONDITION_RE
    if _CONDITION_RE is None:
        pats, f = [], rules_path()
        if f:
            for line in open(f, encoding="utf-8"):
                p = line.rstrip("\n").split("\t")
                if len(p) >= 4 and p[0] == "time_condition":
                    try:
                        re.compile(p[3])
                        pats.append(p[3])
                    except re.error:
                        pass
        _CONDITION_RE = re.compile("|".join(pats), re.I) if pats else False
    return [m.span() for m in _CONDITION_RE.finditer(text)] if _CONDITION_RE else []


def timepoints(text):
    """The distinct times a methods sentence names, in the order written ("from D8.5 to D14.5" -> D8.5, D14.5;
    "at 0, 24 and 48 h" -> 0 h, 24 h, 48 h). Used only when a study measured at more than one of them, which is
    what makes time a factor of the design rather than a detail of one step."""
    out, skip = [], condition_spans(text or "")
    for m in TIME_RE.finditer(text or ""):
        if any(a < m.end() and m.start() < b for a, b in skip):
            continue                 # a growth condition, not a time anything was measured at (rules.tsv)
        stage, lst, lu, one, u = m.groups()
        if stage is not None:
            vals = [("D" + stage, "")]
        elif lst is not None:
            unit = TIME_UNIT.get(lu.lower(), lu.lower())
            vals = [(n, unit) for n in re.findall(r"\d+(?:\.\d+)?", lst)]
        else:
            vals = [(one, TIME_UNIT.get(u.lower(), u.lower()))]
        for v, unit in vals:
            lab = f"{v} {unit}".strip()
            if lab not in out:
                out.append(lab)
    return out


def majority(values):
    """(value, [ids]) for the most common value, earlier ids winning ties; None when no value."""
    seen = {}
    for sid, v in values:
        if v:
            seen.setdefault(v, []).append(sid)
    if not seen:
        return None
    v = max(seen, key=lambda k: len(seen[k]))
    return v, seen[v]


def route_draft(route, by, fit=None, organism=None, used=None):
    """A design draft for Biodes from one route's studies (or its templates when it has none): layout, replicates,
    units and response from the cards' checked fields (most common value, with the studies it comes from); factors,
    levels and any field no card states are added by the model (DRAFT_SCHEMA) and checked against the cited card.

    Studies are read in the order the route itself leans on them: first how many of the plan's steps cite each one
    (used: sid -> that count), then fit (sid -> the same (specific, topics covered) key the routes are ranked on).
    Covering more of the question's topics is not the same as having the design the route needs, and without the
    plan's own vote a study the plan ignored could hand the draft a layout and a unit that contradict, on the same
    screen, the steps printed above them."""
    ids = route["sids"] or route["tids"]
    if fit or used:
        ids = sorted(ids, key=lambda i: (-(used or {}).get(i, 0),
                                         -int(bool((fit or {}).get(i, (False, 0))[0])),
                                         -(fit or {}).get(i, (False, 0))[1]))
    # A study on another species can still show the method, but its unit and its group size describe that species'
    # experiment, not this one: a cow trial must not tell a mouse question that its unit is a cow. So only studies on
    # the question's own organism fill the draft, and a card that names no organism is no longer good enough for it.
    # If that leaves nothing (every study is on something else), the route keeps its old behaviour rather than
    # returning an empty draft, and the organism it came from is named in "other_organism".
    other = None
    # the name itself, not just the word set used to gate on: simitall keys its genome table (chromosome count and
    # cM map) on spec$organism, and a spec that reaches it empty falls back to a generic 5-chromosome genome. The
    # question's own word is preferred; when it named none, the study that decides the organism below also names it.
    oname = next((x.strip() for x in (organism or []) if isinstance(x, str) and x.strip()), None)
    osrc = []
    want = organism_words(organism or [])
    if not want:
        # The question named no organism, so there was nothing to gate against and every species was eligible: a
        # piglet weaning study handed its timepoints to a plant root experiment. One route still describes one
        # experiment, so the best-fitting study on it decides the organism and the rest of the route follows.
        for i in ids:
            nm = ((by[i].get("organism") or {}).get("name"))
            w = organism_words([nm])
            if w:
                want, osrc = w, [i]
                oname = oname or (nm or "").strip()   # the question's own word wins when it named one
                break
    if want:
        mine = [i for i in ids if want & organism_words([((by[i].get("organism") or {}).get("name"))])]
        if mine:
            ids = mine
        else:
            names = [((by[i].get("organism") or {}).get("name")) for i in ids]
            other = next((n for n in names if n), "another organism")
    d, src = {}, {}
    if oname and is_name(oname, 60):
        d["organism"], src["organism"] = oname, osrc
    lay = [(i, ((by[i].get("techniques") or {}).get("layout") or {})) for i in ids]
    lay = [(i, x) for i, x in lay if x.get("verified") and x.get("kind") not in (None, "not_stated")]
    m = majority([(i, (x.get("links") or {}).get("studyforge") or paths_link("layout", x.get("kind"))) for i, x in lay])
    if m:
        d["design.chosen"], src["design.chosen"] = m
    m = majority([(i, first_number(x.get("replication"))) for i, x in lay])
    if m:
        d["design.reps"], src["design.reps"] = m
    # what the study compared and how many units each group had (cards v4). layout describes field and clinical
    # designs and population describes breeding material, so for bench and animal work both are empty and this is the
    # only record of the design there is.
    grp = [(i, ((by[i].get("techniques") or {}).get("groups") or {})) for i in ids]
    grp = [(i, x) for i, x in grp if x.get("verified")]
    m = majority([(i, (x.get("allocation_unit") or "").strip().lower()) for i, x in lay])
    if not m:
        m = majority([(i, clean(x.get("unit") or "").strip().lower()) for i, x in grp])
    if not m:
        # laboratory studies rarely state a layout, so nothing above fires for them; what the study was run on is
        # then the population the card does record (its name, not its kind: "primary human trophoblasts", not
        # "inbred_strains"), which is the same thing Biodes calls the experimental unit.
        pop = [(i, ((by[i].get("techniques") or {}).get("population") or {})) for i in ids]
        m = majority([(i, clean(x.get("name") or "").strip().lower()) for i, x in pop
                      if x.get("verified") and x.get("kind") not in ("not_applicable", None)])
    if m:
        d["experimental_unit"], src["experimental_unit"] = m
    m = majority([(i, (x.get("measured_unit") or "").strip().lower()) for i, x in lay])
    if m and m[0] != d.get("experimental_unit"):
        d["measurement_unit"], src["measurement_unit"] = m
    # a measure the model answered with a sentence comes back clipped by the schema and is no use as a response.
    # one_measure also takes the first quantity when the model answered with a list, which 8.1% of 42,393 v5
    # cards did -- and with it the non-Latin characters it switched into when the list ran out of room. Applied
    # here rather than only in paths.verify so the cards already written need no re-card.
    meas_of = lambda i: paths.one_measure(clean(by[i]["outcome"].get("measure", "")).strip())
    m = majority([(i, meas_of(i)) for i in ids
                  if by[i]["outcome"].get("verified") and is_name(meas_of(i))])
    if m:
        d["primary_outcome.name"], src["primary_outcome.name"] = m
    pop = [(i, ((by[i].get("techniques") or {}).get("population") or {})) for i in ids]
    pop = [(i, x) for i, x in pop if x.get("verified") and x.get("kind") not in ("not_applicable", None)]
    if "design.reps" not in d:
        m = majority([(i, first_number(x.get("n_per_group"))) for i, x in grp])
        if not m:
            # no layout and no group size, so the population's size ("10 mice per group") is the nearest thing the
            # papers give; first_number keeps it to a plausible replicate count.
            m = majority([(i, first_number(x.get("size"))) for i, x in pop])
        if m:
            d["design.reps"], src["design.reps"] = m
    # the groups a study set against each other are a treatment factor, already checked word by word against the
    # paper when the card was made, so they need no second quote check here
    fac = []
    for i, x in grp:
        lv = [c for c in dict.fromkeys(x.get("compared") or []) if c]
        if len(lv) >= 2:
            fac = [{"name": "group", "levels": lv[:8], "from": i, "role": "treatment",
                    "quote": clean(x.get("quote") or "")[:250]}]
            break
    # the germplasm as a factor, so the genetics routes simitall matched have lines to give genotypes to
    fac += genotype_factor(pop, by)
    fac += route_times(route, by, ids)
    # the simulators this route's studies ask for; Biodes passes them straight through to Simitall
    sim, sim_src = route_sim(ids, by)
    d.update(sim)
    src.update(sim_src)
    return {"fields": d, "sources": src, "factors": fac, "ids": ids, "other_organism": other}


def pop_size(text):
    """How many lines, accessions or strains a population has, from the card's own size phrase ("200 RILs", "a
    panel of 1,560 accessions"). The largest number wins, because the phrase often names the parents too ("derived
    from 2 parents, 180 RILs") and the population is the big one. first_number is no use here: it stops at 50,
    which is right for replicates and wrong for germplasm."""
    ns = [int(x.replace(",", "")) for x in re.findall(r"\d[\d,]*", text or "")]
    ns = [n for n in ns if 1 < n <= 100000]
    return max(ns) if ns else None


def genotype_factor(pop, by):
    """The germplasm as a design factor, when a route's studies worked with structured material whose size they
    recorded. simitall recognises a genotype factor only by its name (genetics.json genotype_pattern), so a route
    that reached genetics_cross with nothing named "line" was answered "needs_genotype_factor" and no genotypes
    were simulated at all. The name per population kind comes from techniques.tsv, never from this file.

    Levels are not invented: the factor carries its count and Biodes names them itself (layout_from_spec), the
    same shape Biodes already accepts for a factor named without levels. A card that records no size gives no
    factor, as everywhere else in the draft.
    """
    best = None
    for i, x in pop:
        name = paths.GENO.get(x.get("kind") or "")
        n = pop_size(x.get("size") or "")
        if name and n and (best is None or n > best[1]["n_levels"]):
            best = (i, {"name": name, "n_levels": n, "role": "treatment",
                        "quote": clean(x.get("quote") or "")[:250]})
    if not best:
        return []
    i, f = best
    f["from"] = i
    return [f]


def route_sim(ids, by):
    """Which Simitall simulators this route's studies ask for, and the StudySpec field each answer goes in.

    The cards already name the assays a study ran, the analyses it did and the material's structure, each from a
    fixed vocabulary; techniques.tsv maps that vocabulary onto the words simitall's inst/suite/simulators.tsv
    matches on (assays -> assay_rnaseq, genetics_panel, ...; population.mating -> genetics_cross). Nothing was
    sent before, so every route above the outcome layer stayed off and a question about genes reached Simitall as
    one continuous trait on 8 plants. Only verified card values count, as everywhere else in the draft.

    Returns ({field: value}, {field: [sid]}): assays is a list, population.mating a single value (the most common).
    """
    want, src = {}, {}
    mating, goals = [], {}
    for i in ids:
        t = by[i].get("techniques") or {}
        # verify_techniques drops an assay or analysis whose quote is not in the paper, so one that is still on
        # the card is already verified and carries no flag -- only layout, population and groups are kept-and-marked.
        # Filtering these on x["verified"] discarded every assay on every real card: 0 of 53,981 asked for a
        # simulator, and the rnaseq route only ever fired on a hand-written fixture.
        kinds = [("assay", a.get("kind")) for a in (t.get("assays") or [])]
        kinds += [("analysis", a.get("kind")) for a in (t.get("analyses") or [])]
        pop = t.get("population") or {}
        if pop.get("verified"):
            kinds.append(("population", pop.get("kind")))
        for field, kind in kinds:
            if field == "analysis" and paths.GOAL.get(kind):
                goals.setdefault(paths.GOAL[kind], []).append(i)
            hit = paths.SIM.get((field, kind))
            if not hit:
                continue
            spec_field, value = hit
            if spec_field == "population.mating":
                mating.append((i, value))
            else:
                want.setdefault(value, []).append(i)
    out, out_src = {}, {}
    # what the studies were analysed for. Biodes defaults analysis.goals to treatment_effect when the question
    # says nothing; the route's own studies say what was actually done, and the goal decides what Simitall plants
    # as truth and which engine Bioana fits. Ordered by how many of the route's studies record each.
    if goals:
        rank = sorted(goals, key=lambda g: (-len(goals[g]), g))
        out["analysis.goals"] = rank
        out["analysis.primary_goal"] = rank[0]
        out_src["analysis.goals"] = sorted({i for v in goals.values() for i in v})
        out_src["analysis.primary_goal"] = sorted(goals[rank[0]])
    if want:
        # one entry per simulator, each with the studies that asked for it; order is stable for the display
        out["assays"] = sorted(want)
        out_src["assays"] = sorted({i for v in want.values() for i in v})
    m = majority(mating)
    if m:
        out["population.mating"], out_src["population.mating"] = m
    return out, out_src


def route_times(route, by, ids):
    """Time as a factor, when a route's studies measured the same unit at more than one time. Taken from the steps'
    own words and kept only with the study and sentence it came from, so it is checked like any other factor."""
    for i in ids:
        for st in by[i].get("steps") or []:
            tp = timepoints(st.get("step", "") + " " + st.get("quote", ""))
            if len(tp) >= 2:
                return [{"name": "timepoint", "levels": tp[:8], "from": i, "role": "time",
                         "quote": clean(st.get("quote") or st.get("step") or "")[:250]}]
    return []


def paths_link(field, kind):
    """StudyForge's design for a technique kind (techniques.tsv), for cards whose links were stripped."""
    try:
        import paths
        return paths.LINKS.get((field, kind), {}).get("studyforge")
    except Exception:
        return None


# the draft fields the model may read from a path's own words, and how each is turned into a Biodes value
READ_FIELDS = {"experimental_unit": ("experimental_unit", lambda v: " ".join(v.lower().split())),
               "measurement_unit": ("measurement_unit", lambda v: " ".join(v.lower().split())),
               "replicates": ("design.reps", first_number)}


def check_design(draft, by):
    """The design fields the model read from the steps, kept only where the cited path really writes them: the quote
    must be in that card, and a replicate count must be a number of that quote. Laboratory studies state a layout far
    less often than field or clinical ones, so without this a route of theirs reaches Biodes with no unit and no n,
    and Biodes falls back to its own defaults. Returns {field: (value, [sid])}."""
    out = {}
    for key, (path, conv) in READ_FIELDS.items():
        f = (draft or {}).get(key)
        if not isinstance(f, dict):
            continue
        c, q = by.get(f.get("from")), f.get("quote", "")
        if not c or not found_in(q, all_text(c)):
            continue
        v = conv(clean(f.get("value") or ""))
        # a value the path does not actually write is a guess, so every word (or the number) must be in the quote
        ql = " ".join(q.lower().split())
        if path == "design.reps":
            ok = v is not None and str(v) in ql
        else:
            ok = bool(v) and any(w in ql for w in retrieve.tokens(v))
        if ok:
            out[path] = (v, [f["from"]])
    if out.get("measurement_unit", (None,))[0] == out.get("experimental_unit", (object(),))[0]:
        out.pop("measurement_unit")
    return out


def check_factors(factors, by):
    """Factors whose path is cited and whose quote is in that card; each level with a number must have its number in
    the quote, each other level a word of it in the quote; a factor keeps at least two levels."""
    out = []
    for f in factors or []:
        c = by.get(f.get("from"))
        q = f.get("quote", "")
        if not c or not found_in(q, all_text(c)):
            continue
        ql = " ".join(q.lower().split())
        lv = []
        for x in f.get("levels") or []:
            nums = re.findall(r"\d+(?:\.\d+)?", x)
            ok = all(n in ql for n in nums) if nums else any(w in ql for w in retrieve.tokens(x))
            if ok and x not in lv:
                lv.append(x)
        if len(lv) >= 2 and f.get("name"):
            out.append({"name": f["name"].strip(), "levels": lv, "from": f["from"], "role": "treatment", "quote": q})
    return out


def core_text(c):
    """Title, topic, start and result of a card: where the main topic must show (not its methods steps)."""
    o, st = c.get("outcome", {}), c.get("start", {})
    return " ".join([c.get("title", ""), c.get("topic", ""), st.get("what", ""), st.get("quote", ""),
                     o.get("measure", ""), o.get("what", ""), o.get("quote", "")])


# a number the model wrote with a unit ("4 deg C", "7 days", "250 mg"): the dangerous part of a written step,
# because a wrong one reads exactly like a right one
STEP_NUM_RE = re.compile(r"(?<![\w.])(\d+(?:\.\d+)?)\s*(?:\u00b0\s*[CF]\b|deg\s*[CF]\b|%|[a-zA-Z]{1,12}\b)")


def loose_numbers(step, text):
    """The numbers a plan step states with a unit that its own cited study never states. The step itself is written
    by the model, not quoted, so it can finish "low-temperature stress treatment" with the values that sentence
    usually ends with (4 deg C, 7 days) while the paper said 5 deg C and never gave a duration. The judge cannot
    catch this: it is asked whether the study contains the step, and it does. So the numbers are checked one by
    one against the study's own words, which is the same standard every quote on a card already had to meet."""
    out = []
    for m in STEP_NUM_RE.finditer(step or ""):
        n = m.group(1)
        if not re.search(r"(?<![\d.])" + re.escape(n) + r"(?![\d.])", text or ""):
            out.append(m.group(0).strip())
    return list(dict.fromkeys(out))


def all_text(c):
    """Every quoted or written part of a card, for checking the quotes of reported values."""
    return " ".join([core_text(c), *[s.get("step", "") + " " + s.get("quote", "") for s in c.get("steps", [])]])


def found_in(quote, text):
    q = " ".join((quote or "").lower().split())
    return bool(q) and q in " ".join(text.lower().split())


def card_text(c):
    return " ".join([c.get("topic", ""), c["start"].get("what", ""), *[s["step"] for s in c.get("steps", [])],
                     c["outcome"].get("measure", ""), c["outcome"].get("what", "")])


def card_brief(sid, c):
    steps = "; ".join(s["step"] for s in c.get("steps", []))
    t = c.get("techniques") or {}
    lay, pop = t.get("layout") or {}, t.get("population") or {}
    tech = "; ".join(x for x in [
        lay.get("verified") and lay.get("kind") != "not_stated" and
        f"layout {lay.get('name') or lay.get('kind')}, {lay.get('replication', '')}, treatments on {lay.get('allocation_unit', '')}, measured on {lay.get('measured_unit', '')}",
        pop.get("verified") and pop.get("kind") != "not_applicable" and f"population {pop.get('name') or pop.get('kind')} {pop.get('size', '')}",
        t.get("assays") and "measured with " + ", ".join(a["name"] for a in t["assays"]),
        t.get("analyses") and "analysed with " + ", ".join(a["name"] for a in t["analyses"])] if x)
    return (f"[{sid}] ({c['pmcid']}) {c.get('title', '')}\nobjective {c['objective']}, approach {c['approach']}, topic {c['topic']}, setting {c['setting']}.\n"
            f"Start: {c['start']['what']}\nSteps: {steps}\n" + (f"Techniques: {tech}\n" if tech else "") +
            f"Found: {c['outcome']['measure']} {c['outcome']['direction']}: {c['outcome']['what']}")


class IdfTable:
    """The corpus index's word weights only (vocab + idf), for deployments without the full index (export_cards.py)."""
    def __init__(self, path):
        d = json.load(open(path, encoding="utf-8"))
        self.vocab = {t: i for i, t in enumerate(d["terms"])}
        self.idf = d["idf"]


class CardIndex:
    """Word ranking over the cards (BM25 over card text, idf from the corpus index). Cards may carry their tokens
    in "_toks" (computed once at load in a long-running service)."""
    def __init__(self, cards, idf_index):
        self.cards, self.ix = cards, idf_index
        self.toks = [c.get("_toks") or retrieve.tokens(card_text(c)) for c in cards]
        self.pos = {id(c): i for i, c in enumerate(cards)}
        self.avg = sum(map(len, self.toks)) / max(1, len(self.toks))

    def rank(self, query, k):
        qt = [t for t in dict.fromkeys(retrieve.tokens(query)) if t in self.ix.vocab]
        out = []
        for i, toks in enumerate(self.toks):
            c = Counter(toks)
            s = sum(self.ix.idf[self.ix.vocab[t]] * c[t] * 2.2 / (c[t] + 1.2 * (0.25 + 0.75 * len(toks) / self.avg)) for t in qt if t in c)
            if s > 0:
                out.append((s, i))
        return [self.cards[i] for s, i in sorted(out, reverse=True)[:k]]


_ORGANISM_ROWS = None


def organism_rows():
    """The rulebook's organism rows: a canonical name and the regex that recognises it. 735 of them, written for
    Biodes and read here too, so the vocabulary lives in one table rather than in two codebases."""
    global _ORGANISM_ROWS
    if _ORGANISM_ROWS is None:
        out, f = [], rules_path()
        if f:
            for line in open(f, encoding="utf-8"):
                p = line.rstrip("\n").split("\t")
                if len(p) < 4 or p[0] != "organism":
                    continue
                # 14 of the rows are regexes and 721 are plain words ("wistar rats", "c57bl/6j"); a word row is
                # matched whole so that "rat" does not fire inside "strategy"
                try:
                    out.append((p[1], re.compile(p[3] if p[2] == "regex" else
                                                 r"\b" + re.escape(p[3]) + r"\b", re.I)))
                except re.error:
                    pass
        _ORGANISM_ROWS = out
    return _ORGANISM_ROWS


def organism_words(names):
    """The words of 4+ letters that name an organism, for matching a question against a card. A name is also
    resolved through the rulebook to its canonical form, so "maize" carries "Zea mays" with it: what the reader
    happens to write varies between runs, and one run that returned ["maize", ""] instead of ["maize", "Zea mays"]
    searched 593 of this organism's 2543 papers and answered a question it should have answered well."""
    names = [n for n in names if (n or "").strip()]
    for n in list(names):
        names += [canon for canon, rx in organism_rows() if rx.search(n)]
    return {w for n in names for w in retrieve.TOKEN.findall((n or "").lower()) if len(w) >= 4}


def organism_pool_note(names):
    """What the question's organism resolved to, for the line that reports the pool."""
    return sorted({canon for n in names if (n or "").strip() for canon, rx in organism_rows() if rx.search(n)})


def organism_match(card, want):
    """Whether a card is on one of the wanted organisms. A card that names none (v1, carded for one organism) counts
    as a match here, so that the old cards keep answering; the draft is stricter (route_draft)."""
    if not want:
        return True
    org = (card.get("organism") or {}).get("name")
    return org is None or bool(want & organism_words([org]))


def organism_cards(cards, names):
    """Cards on the question's organism; cards without an organism field are kept."""
    want = organism_words(names)
    return [c for c in cards if organism_match(c, want)] if want else cards


def link(p):
    return f"https://pmc.ncbi.nlm.nih.gov/articles/{p}/"


def render_card(sid, c, cover):
    # every line is model-written, so it goes through clean(); a start whose quote is not in the paper is left out
    # altogether rather than shown with a warning, because its wording is then unsupported like the quote.
    L = [f"  - **{sid}** [{c['pmcid']}]({link(c['pmcid'])}) ({c.get('year', '')}, {c['setting']})" +
         (f" *(covers {', '.join(cover)} only)*" if cover else "") + f": {clean(c['title'])}"]
    if c["start"].get("verified"):
        L.append(f"    - Start: {clean(c['start']['what'])} — \"{clean(c['start']['quote'])}\"")
    L += [f"    - Step {k}: {clean(s['step'])} — \"{clean(s['quote'])}\"" for k, s in enumerate(c.get("steps", []), 1)]
    L += technique_lines(c.get("techniques"))
    genes = [g for g in c.get("genes") or [] if g.get("role") in ("studied", "candidate")]
    if genes:
        L.append("    - Genes: " + ", ".join(f"{clean(g['name'])} ({g['role']})" for g in genes))
    o = c["outcome"]
    L += [f"    - Found: {clean(o['measure'])} {o['direction'].replace('_', ' ')}: {clean(o['what'])}" +
          (f" — \"{clean(o['quote'])}\"" if o.get("verified") else " *(no checked quote for the result)*")]
    return L


def clean(text):
    """Model-written text without CJK characters (the 72B teacher sometimes slips a Chinese word into English text)."""
    return re.sub(r"\s{2,}", " ", re.sub(r"[\u3000-\u9fff\uac00-\ud7af\uff00-\uffef]+", " ", text or "")).strip()


def technique_lines(t):
    """Cards v3: the checked techniques and what in the suite can run them (techniques.tsv)."""
    if not t:
        return []
    def one(x, show_links=True):
        # suite links only where they decide what can be run (layout: StudyForge; population: Simitall); for every
        # assay and analysis they only repeat the same few routes. Letters outside the paper's script, which the
        # teacher sometimes slips into a name, are dropped.
        links = ", ".join(f"{k}: {v}" for k, v in (x.get("links") or {}).items()) if show_links else ""
        name = clean(x.get("name") or x.get("kind", "").replace("_", " "))
        return name + (f" [{links}]" if links else "")
    L = []
    grp = t.get("groups") or {}
    if grp.get("verified"):
        # cards v4: what the study set against what, and how many units in each. For bench and animal work this is
        # the whole of the recorded design, so it is shown first and on every card that has it.
        lv = [clean(x) for x in dict.fromkeys(grp.get("compared") or []) if clean(x)]
        n, u = clean(grp.get("n_per_group")), clean(grp.get("unit"))
        if lv or n:
            per = "; ".join(x for x in (f"{n} per group" if n else "", f"one unit = {u}" if u else "") if x)
            L.append("    - Compared: " + (" vs ".join(lv[:8]) or "not stated") + (f" ({per})" if per else ""))
    lay, pop = t.get("layout") or {}, t.get("population") or {}
    if lay.get("verified") and lay.get("kind") not in ("not_stated", None):
        au, mu = lay.get("allocation_unit"), lay.get("measured_unit")
        units = f"treatments on {au}" + (f", measured on {mu}" if mu and mu != au else "") if au else ""
        extra = "; ".join(x for x in (lay.get("replication"), units) if x)
        L.append(f"    - Layout: {one(lay)}" + (f" ({extra})" if extra else ""))
    if pop.get("verified") and pop.get("kind") not in ("not_applicable", None):
        L.append(f"    - Population: {one(pop)}" + (f" ({pop['size']})" if pop.get("size") else ""))
    if t.get("assays"):
        L.append("    - Measured with: " + "; ".join(one(x, False) for x in t["assays"]))
    if t.get("analyses"):
        L.append("    - Analysed with: " + "; ".join(one(x, False) for x in t["analyses"]))
    return L


TRAITS = None     # traits.Traits when --ontology is given; otherwise measures are listed as written


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--paths", required=True, nargs="+", help="one or more card files (shards); a paper carded twice keeps its last card")
    ap.add_argument("--index", required=True, help="the corpus index (for word weights)")
    ap.add_argument("--questions", required=True)
    ap.add_argument("--out-root", required=True)
    ap.add_argument("--job-id", required=True)
    ap.add_argument("--pool", type=int, default=40)
    ap.add_argument("--keep", type=int, default=10)
    ap.add_argument("--backend", default="vllm", choices=["vllm", "gemini", "fake"],
                    help="vllm: Qwen2.5-72B on a GPU (the full advisor); gemini: Gemini over the internet (gemini.py)")
    ap.add_argument("--max-num-seqs", type=int, default=32)
    ap.add_argument("--ontology", nargs="*", default=[],
                    help="OBO trait ontologies (TO, VT, CMO, ...): outcomes grouped by their trait levels (traits.py)")
    a = ap.parse_args()
    global TRAITS
    TRAITS = traits.Traits(a.ontology) if a.ontology else None
    out = Path(a.out_root) / f"paths_{Path(a.questions).stem}_{a.job_id}"
    if out.exists():
        sys.exit(f"{out} exists; never overwritten")
    by_pmcid = {}
    for f in a.paths:
        for l in open(f, encoding="utf-8"):
            c = json.loads(l)
            if "error" not in c:
                by_pmcid[c["pmcid"]] = c
    cards = list(by_pmcid.values())
    corpus_ix = retrieve.Index(a.index)
    qs = [l.strip() for l in open(a.questions, encoding="utf-8") if l.strip() and not l.lstrip().startswith("#")]
    if a.backend == "fake":
        be = Fake()
    else:
        be = (gemini.Gemini(cache=os.environ.get("BIODES_GEMINI_CACHE") or str(Path(a.out_root) / "gemini_cache"))
              if a.backend == "gemini" else answer.Teacher(a.max_num_seqs))
        for sc, n in ((READ_SCHEMA, 220), (PLAN_SCHEMA, 2600), (STEP_SCHEMA, 40), (VALUE_SCHEMA, 900), (DRAFT_SCHEMA, 700)):
            be.params[id(sc)] = be._mk(sc, n)
    t0 = time.time()
    rows = answer_all(qs, cards, corpus_ix, be, a.pool, a.keep)
    secs = time.time() - t0
    out.mkdir(parents=True)
    report(rows, out / "report.md", {"version": VERSION, "paths": " ".join(a.paths), "job": a.job_id, "cards": len(cards),
                                        "model": getattr(be, "model", "Qwen2.5-72B-Instruct-AWQ" if a.backend == "vllm" else a.backend)})
    with open(out / "answers.jsonl", "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    with open(out / "review.tsv", "w", encoding="utf-8") as f:
        f.write("q\titem\ttext\tpmcid\tuseful (y/n)\tsupported (y/n/na)\tnote\n")
        for r in rows:
            f.write(f"Q{r['q']}\tanswer\t{r['question']}\t\t\t\t\n")
            for k in r["kept"]:
                f.write(f"Q{r['q']}\t{k['sid']}\tpath: {k['card']['approach']} -> {k['card']['outcome']['measure']} {k['card']['outcome']['direction']}\t{k['card']['pmcid']}\t\t\t\n")
            for ro, route in enumerate(r.get("routes", []), 1):
                for n, st in enumerate(route["plan"]["steps"], 1):
                    f.write(f"Q{r['q']}\troute{ro}.{n}\t{st['step']}\t{','.join(st['from'])}\t\t{'na' if not st['from'] else ''}\t\n")
            for v in r.get("values", []):
                f.write(f"Q{r['q']}\tvalue\t{v['path']}: {v['value']}\t\t\t\t\n")
    s = {"questions": len(rows), "with_paths": sum(bool(r["kept"]) for r in rows), "paths_kept": sum(len(r["kept"]) for r in rows),
         "routes": sum(len(r.get("routes", [])) for r in rows),
         "plan_steps": sum(len(ro["plan"]["steps"]) for r in rows for ro in r.get("routes", [])),
         "plan_steps_from_papers": sum(bool(st["from"]) for r in rows for ro in r.get("routes", []) for st in ro["plan"]["steps"]),
         "plan_steps_dropped_no_value": sum(len(ro.get("dropped_steps", [])) for r in rows for ro in r.get("routes", [])),
         "values_reported": sum(len(r.get("values", [])) for r in rows),
         "papers_left_out_topic_only_in_methods": sum(len(r.get("topic_not_shown", [])) for r in rows),
         "cards": len(cards), "version": VERSION, "job_id": a.job_id, "seconds": round(secs, 1),
         "backend": be.usage() if hasattr(be, "usage") else {"model": "Qwen2.5-72B-Instruct-AWQ" if a.backend == "vllm" else a.backend}}
    (out / "summary.json").write_text(json.dumps(s, indent=1))
    print(json.dumps(s)); print(f"report: {out / 'report.md'}")


def judge_job(r, c, terms):
    rd, q = r["read"], r["question"]
    objs = " or ".join(o for o in (rd.get("objective"), rd.get("also_objective")) if o and o != "none")
    also = f" (also called: {', '.join(terms)})" if terms else ""
    return (JUDGE_SYSTEM, f"Question: {q}\nQuestion's objective: {objs}\nMain topic: {rd['topics'][0]}{also}\n"
                          f"Aspects: {'; '.join(rd['aspects']) or 'none'}\nSpecific thing asked: {rd.get('specific', '')}\n\n"
                          f"Study path:\n{card_brief('S', c)}", judge_schema(rd["aspects"]))


def judge_into(rows, texts, pools=None):
    """The judge's verdicts, in job order, into each row's judged list (pools: the cards judged per row; default
    each row's pool)."""
    verdicts = iter(answer.parse(t) or {} for t in texts)
    for r, pool in zip(rows, pools or [r["pool"] for r in rows]):
        for c in pool:
            v = next(verdicts)
            # covers: the main topic first (required to be kept, with words from the card's title, topic, start or
            # result that show it), then the aspects the study also works on
            main_ok = bool(v.get("covers_main_topic")) and found_in(v.get("topic_quote"), core_text(c))
            if v.get("covers_main_topic") and not main_ok:
                r.setdefault("topic_not_shown", []).append(c["pmcid"])
            cov = ([r["read"]["topics"][0]] if main_ok else []) + \
                  [t for t in dict.fromkeys(v.get("covers_aspects") or []) if t in r["read"]["aspects"]]
            r["judged"].append((c, bool(v.get("same_objective")), cov, bool(v.get("answers_specific"))))


_TOPIC_TERMS = None


def rules_path():
    """Biodes' rulebook (BioDesignGPT inst/agent/rules.tsv): BIODES_RULES, else a copy next to this file (the Space
    pack), else the BioDesignGPT checkout beside BioCore. None when none is found (no widening)."""
    here = os.path.dirname(os.path.abspath(__file__))
    for f in (os.environ.get("BIODES_RULES", ""), os.path.join(here, "rules.tsv"),
              os.path.join(here, "..", "..", "BioDesignGPT", "inst", "agent", "rules.tsv"),
              os.path.join(here, "..", "..", "biodesigngpt", "inst", "agent", "rules.tsv")):
        if f and os.path.exists(f):
            return f
    return None


def topic_terms_for(text):
    """Narrower terms and synonyms (rules.tsv category topic_term) for every row whose words all appear in the text."""
    global _TOPIC_TERMS
    if _TOPIC_TERMS is None:
        _TOPIC_TERMS = []
        f = rules_path()
        if f:
                for line in open(f, encoding="utf-8"):
                    p = line.rstrip("\n").split("\t")
                    if len(p) >= 4 and p[0] == "topic_term":
                        _TOPIC_TERMS.append((set(retrieve.tokens(p[1])), [x.strip() for x in p[3].split(";") if x.strip()]))
    words = set(retrieve.tokens(text))
    return list(dict.fromkeys(t for need, ts in _TOPIC_TERMS if need and need <= words for t in ts))


def answer_all(qs, cards, corpus_ix, be, n_pool=40, n_keep=10, n_widen=3):
    """The advisor for a list of questions over a list of cards; returns one row per question (see report_text).
    corpus_ix needs only .vocab and .idf (retrieve.Index, or IdfTable for a slim deployment)."""
    reads = [answer.parse(t) or {} for t in be.run([(READ_SYSTEM, q, READ_SCHEMA) for q in qs])]
    rows, jobs = [], []
    for i, (q, rd) in enumerate(zip(qs, reads), 1):
        rd["search_terms"] = rd.get("search_terms") or []
        main = rd.get("main_topic") or q[:40]
        aspects = [x for x in dict.fromkeys(rd.get("aspects") or []) if x and x != main]
        rd["topics"] = [main, *aspects]; rd["aspects"] = aspects
        # cards on the question's organism (v2 cards name it; v1 cards, carded for one organism, have none and stay)
        mine = organism_cards(cards, rd.get("organism") or [])
        r_org = "named" if rd.get("organism") else "none named"
        if rd.get("organism") and not mine:
            mine, r_org = cards, "no card on this organism; all organisms searched"
        cix = CardIndex(mine, corpus_ix)
        aspect_words = {w for x in aspects for w in retrieve.tokens(x)}
        terms = [t for t in dict.fromkeys(rd.get("search_terms") or [])
                 if t and t != main and not (set(retrieve.tokens(t)) & aspect_words)]
        rd["search_terms"] = terms
        ranked = cix.rank(" ".join([q, main, main, *terms, *aspects, rd.get("specific", "")]), n_pool * 5)
        # a candidate must hold every word of the main topic or of one of its search terms (so "heavy rain" does not
        # match "heavy metal"); if that leaves fewer than 5, the word ranking alone decides
        # The rulebook's names for this topic also let a candidate through, not only the words the question used.
        # Asking and writing differ: "cold susceptibility" was rejecting 2557 maize papers that say "cold
        # tolerance", because every word of the asked phrase had to appear. They are not added to the search terms,
        # so the ranking, what the report says it searched for, and the widening below are all unchanged.
        phrases = [set(retrieve.tokens(x)) for x in [main, *terms, *topic_terms_for(q + " " + main)]
                   if retrieve.tokens(x)]
        whole = [c for c in ranked if any(p <= set(cix.toks[cix.pos[id(c)]]) for p in phrases)]
        pool = (whole if len(whole) >= 5 else ranked)[:n_pool]
        rows.append({"q": i, "question": q, "read": rd, "pool": pool, "organism_cards": len(mine), "organism_note": r_org,
                     "cix": cix, "judged": []})
        jobs += [judge_job(rows[-1], c, terms) for c in pool]
    judge_into(rows, be.run(jobs))
    # widening: a question with fewer than n_widen studies kept is searched again with the vocabulary's narrower terms
    # and synonyms for its topic (rules.tsv topic_term), and only the new candidates are judged
    jobs, wide = [], []
    for r in rows:
        if sum(1 for _, same, cov, _ in r["judged"] if same and cov and cov[0] == r["read"]["topics"][0]) >= n_widen:
            continue
        extra = [t for t in topic_terms_for(r["question"] + " " + r["read"]["topics"][0]) if t not in r["read"]["search_terms"]]
        if not extra:
            continue
        seen = {c["pmcid"] for c in r["pool"]}
        cix = r["cix"]
        ranked = cix.rank(" ".join([r["read"]["topics"][0], *extra, *r["read"]["aspects"]]), n_pool * 5)
        # a topic's synonyms are written for every organism, so a plant question picks up animal wording and the
        # other way round ("cold" -> "shivering response"). Rather than ask what kind of organism this is, name only
        # the terms some paper of this organism actually uses: its own cards answer that for us.
        phrases = [(x, set(retrieve.tokens(x))) for x in extra if retrieve.tokens(x)]
        used, new = set(), []
        for c in ranked:
            hit = [x for x, ph in phrases if ph <= set(cix.toks[cix.pos[id(c)]])]
            if not hit:
                continue
            used.update(hit)
            if c["pmcid"] not in seen and len(new) < n_pool:
                new.append(c)
        r["widened"] = [x for x in extra if x in used]
        r["pool"] = r["pool"] + new
        wide.append((r, new))
        jobs += [judge_job(r, c, r["read"]["search_terms"] + extra) for c in new]
    if jobs:
        judge_into([w for w, _ in wide], be.run(jobs), pools=[n for _, n in wide])
    plan_jobs, value_jobs, draft_jobs = [], [], []
    for r in rows:
        judged = r.pop("judged")
        # "other" is what the reader returns when a question fits none of the objectives: what should I measure,
        # which phenotypes go with this assay, how do people usually do this. No card can then have "the same
        # objective", so requiring one empties every such answer. The main topic is what carries it instead.
        r["open_objective"] = not ({r["read"].get("objective"), r["read"].get("also_objective")} - {"other", "none", None})
        keep = [x for x in judged if (x[1] or r["open_objective"]) and x[2] and x[2][0] == r["read"]["topics"][0]]
        keep.sort(key=lambda x: (not x[3], len(x[2]) < len(r["read"]["topics"])))
        keep = keep[:n_keep]
        r["kept"] = [{"sid": f"S{k}", "card": c, "covers": None if len(cov) == len(r["read"]["topics"]) else cov, "specific": sp}
                     for k, (c, _, cov, sp) in enumerate(keep, 1)]
        r["other_objective"] = [c for c, same, cov, _ in judged if not same and cov and cov[0] == r["read"]["topics"][0]][:3]
        # method templates: studies with the question's objective on other topics (e.g. breeding schemes for another
        # trait when no low-N breeding study exists), chosen by the card's own objective, best-documented first
        kept_ids = {c["pmcid"] for c, *_ in keep}
        obj = {r["read"].get("objective"), r["read"].get("also_objective")} - {None, "none"}
        topic_words = {t for x in [r["read"]["topics"][0], *r["read"].get("search_terms", [])] for t in retrieve.tokens(x)}
        method_src = " ".join(r["read"]["aspects"]) or " ".join([r["question"], r["read"].get("specific", "")])
        method_q = " ".join(t for t in retrieve.tokens(method_src) if t not in topic_words)
        ranked = [c for c in r["cix"].rank(method_q, 300) if c.get("objective") in obj and c["pmcid"] not in kept_ids]
        rest = sorted([c for c in r["cix"].cards if c.get("objective") in obj and c["pmcid"] not in kept_ids and c not in ranked],
                      key=lambda c: (-len(c.get("steps", [])), not c["outcome"].get("verified")))
        r["templates"] = (ranked + rest)[:3]
        r["template_ids"] = {f"T{k}": c for k, c in enumerate(r["templates"], 1)}
        r.pop("pool"); r.pop("cix")
        # routes: one plan per approach of the kept studies (largest first, at most 3); with no kept study, the
        # templates' approaches. Each route sees its own studies and the templates of the same approach (or all
        # templates when none matches).
        groups = {}
        for k in r["kept"]:
            groups.setdefault(k["card"]["approach"], []).append(k["sid"])
        if not groups:
            # No study in the papers covers this question. A template is a study of another topic, kept to show how
            # such work is laid out, and a layout only transfers within the same system: a maize field trial says
            # something about another maize question and nothing about a mouse one. So the templates that share the
            # question's organism carry a worked example, and when none does the question gets no route at all
            # rather than three built out of strangers -- a hundred-question run produced one with no evidence,
            # three routes, and seventeen steps BioCore had written itself under confident headings.
            want = organism_words(r["read"].get("organism") or [])
            tmpl = sorted(r["template_ids"].items())
            # with no organism named there is no system to transfer a layout to, so the templates are strangers
            # on every count and carry one worked example between them rather than one route each. "What design
            # should I use to test a diagnostic test against a gold standard?" was getting three routes and
            # fifteen steps BioCore had written itself, out of maize papers on kernel row number.
            for t, c in (tmpl if want else tmpl[:1]):
                if not want or organism_match(c, want):
                    groups.setdefault(c["approach"], [])
        r["routes"] = []
        nt = len(r["read"]["topics"])
        fit = {k["sid"]: (k["specific"], len(k["covers"]) if k["covers"] else nt) for k in r["kept"]}
        # routes in order of how well their studies fit the question (the specific thing asked, then the topics
        # covered), then by number of studies
        rank = lambda sids: (-max((fit[x][0] for x in sids), default=False), -max((fit[x][1] for x in sids), default=0), -len(sids))
        for appr, sids in choose_routes(groups, rank):
            tids = [t for t, c in r["template_ids"].items() if c["approach"] == appr] or list(r["template_ids"])
            r["routes"].append({"approach": appr, "sids": sids, "tids": tids, "question": r["question"]})
        by = {**{k["sid"]: k["card"] for k in r["kept"]}, **r["template_ids"]}
        for route in r["routes"]:
            briefs = "\n\n".join([card_brief(sid, by[sid]) for sid in route["sids"]] +
                                   [card_brief(t, by[t]) + "\n(method template: same objective, another topic)" for t in route["tids"]])
            plan_jobs.append(((fit, r["read"].get("organism")), route, (PLAN_SYSTEM, f"Question: {r['question']}\nSpecific thing asked: {r['read'].get('specific', '')}\n"
                                                   f"Route: {route['approach'].replace('_', ' ')}\n\nStudy paths:\n\n{briefs}", PLAN_SCHEMA), by))
            route["draft"] = route_draft(route, by, fit, r["read"].get("organism"))
            route["shape"] = route_shape(route, by, route["draft"])
            draft_jobs.append((route, by, (DRAFT_SYSTEM, f"Question: {r['question']}\n\nStudy paths:\n\n{briefs}", DRAFT_SCHEMA)))
        if r["read"].get("asks_for_value") and r["kept"]:
            value_jobs.append((r, (VALUE_SYSTEM, f"Question: {r['question']}\n\nStudy paths:\n\n" +
                                   "\n\n".join(card_brief(k["sid"], k["card"]) for k in r["kept"]), VALUE_SCHEMA)))
    plans = be.run([j for _, _, j, _ in plan_jobs])
    # the plan is read before the draft is settled: which studies a route's steps actually cite is the best evidence
    # of which study's design that route is, and the draft is rebuilt in that order.
    for (_, route, _, _), t in zip(plan_jobs, plans):
        route["plan"] = answer.parse(t) or {"steps": [], "decide": []}
        # only the paths this route was written from: the plan saw no others, and a step citing a card listed under
        # another route sent the reader to a study its own tab does not show. An out-of-route name is dropped here
        # and the re-attribution below offers the step this route's own paths instead.
        own = set(route["sids"]) | set(route["tids"])
        for st in route["plan"]["steps"]:
            st["from"] = [s for s in st.get("from") or [] if s in own]
    for (ctx, route, _, by) in plan_jobs:
        used = {}
        for st in route["plan"]["steps"]:
            for sid in st["from"]:
                used[sid] = used.get(sid, 0) + 1
        route["draft"] = route_draft(route, by, ctx[0], ctx[1], used)
        route["shape"] = route_shape(route, by, route["draft"])
    for (route, by, _), t in zip(draft_jobs, be.run([j for _, _, j in draft_jobs])):
        # the model's treatment factors first, then the time factor route_draft already read from the steps
        times = route["draft"]["factors"]
        parsed = answer.parse(t) or {}
        # only the studies route_draft kept may fill the design (the question's own organism, when it names one)
        donors = {i: by[i] for i in route["draft"].get("ids") or by}
        got = check_factors(parsed.get("factors"), donors)
        names = {f["name"].strip().lower() for f in got}
        route["draft"]["factors"] = got + [f for f in times if f["name"] not in names]
        # the cards' own structured fields win; what the model read from the steps fills only what they left empty
        for path, (v, sids) in check_design(parsed, donors).items():
            if path not in route["draft"]["fields"]:
                route["draft"]["fields"][path] = v
                route["draft"]["sources"][path] = sids
    step_jobs = []
    for (_, route, _, by) in plan_jobs:
        for st in route["plan"]["steps"]:
            # every step is checked once for a concrete value (with its first path, or alone)
            cited = st["from"] or [None]
            for s in cited:
                path = card_brief(s, by[s]) if s else "(none)"
                step_jobs.append((st, s, (STEP_SYSTEM, f"Question: {route['question']}\nPlan step: {st['step']}\n\nStudy path:\n{path}", STEP_SCHEMA)))
    for (st, s, _), t in zip(step_jobs, be.run([j for _, _, j in step_jobs])):
        v = answer.parse(t) or {}
        if s and not v.get("in_path"):
            st.setdefault("not_in", []).append(s)
        st["has_value"] = st.get("has_value", False) or bool(v.get("has_value"))
        st["serves"] = st.get("serves", False) or bool(v.get("serves_question"))
    for (_, route, _, _) in plan_jobs:
        steps = route["plan"]["steps"]
        route["dropped_steps"] = [st["step"] for st in steps if not st.get("has_value")]
        route["plan"]["steps"] = [st for st in steps if st.get("has_value")]
        for st in route["plan"]["steps"]:
            st["from"] = [s for s in st["from"] if s not in st.get("not_in", [])]
    # A step is only BioCore's own suggestion when no paper of the route has it. The model often writes a real step
    # and names the wrong path for it (S4's list of measurements, cited to S1), and checking the named path alone
    # threw the paper away. So try the route's other paths before giving up; the check itself is unchanged.
    again = []
    for (_, route, _, by) in plan_jobs:
        others = [s for s in route["sids"] + route["tids"] if s in by]
        for st in route["plan"]["steps"]:
            if st["from"]:
                continue
            for s in others:
                if s in (st.get("not_in") or []):
                    continue
                again.append((st, s, (STEP_SYSTEM, f"Question: {route['question']}\nPlan step: {st['step']}\n\n"
                                                   f"Study path:\n{card_brief(s, by[s])}", STEP_SCHEMA)))
    for (st, s, _), t in zip(again, be.run([j for _, _, j in again])):
        if not st["from"] and (answer.parse(t) or {}).get("in_path"):
            st["from"] = [s]          # the first path of the route that really has it
    # a written step can state a number its own study never gave; checked against the study it cites, as every
    # quote on a card already is
    for (_, route, _, by) in plan_jobs:
        for st in route["plan"]["steps"]:
            # the question counts as a source for its own numbers: "I have 300 rice accessions" is the person's
            # figure, and a step repeating it is quoting them, not inventing
            text = " ".join([route["question"]] + [all_text(by[x]) for x in st["from"] if x in by])
            st["loose"] = loose_numbers(st.get("step", ""), text) if st["from"] else []
    # how much of each route the papers really recorded, and the thin ones last: the relation pass below stores
    # route positions, so the order has to be settled before it runs
    for r in rows:
        by = {**{k["sid"]: k["card"] for k in r["kept"]}, **r.get("template_ids", {})}
        for ro in r.get("routes") or []:
            ro["evidence"] = route_evidence(ro, by)
        asp = r["read"].get("aspects") or []
        ros = r.get("routes") or []
        mat = r["read"].get("material")
        for ro in ros:
            ro["aspects"] = route_aspects(ro, r["kept"], asp)
            ro["material"] = route_material(ro, by, mat)
        covered = {a for ro in ros for a in ro["aspects"]}
        for ro in ros:
            # only what some other route does cover: an aspect no study covers is the question's gap, reported once
            ro["misses"] = [a for a in asp if a in covered and a not in ro["aspects"]]
        r["aspects_uncovered"] = [a for a in asp if a not in covered]
        # a route that cannot do what was asked sinks below one that can, and a thin route below a fuller one
        ros.sort(key=lambda ro: (len(ro["misses"]), bool(ro["evidence"]["thin"])))
    # routes are either stages of one study (one route's readout is the next one's material) or alternatives the
    # researcher picks between. Offering to combine alternatives would propose a study nobody should run, and one
    # budget split across them underpowers every one, so the relation is judged before anything is offered.
    rel_jobs = []
    for r in rows:
        ros = [(i, ro) for i, ro in enumerate(r.get("routes") or []) if ro.get("shape")]
        for i, a in ros:
            for k, b in ros:
                if i != k:
                    rel_jobs.append((r, i, k, (RELATION_SYSTEM, f"Question: {r['question']}\n\nFirst route "
                                               f"({a['approach'].replace('_', ' ')}):\n{shape_brief(a)}\n\nSecond route "
                                               f"({b['approach'].replace('_', ' ')}):\n{shape_brief(b)}", RELATION_SCHEMA)))
    for (r, i, k, _), t in zip(rel_jobs, be.run([j for _, _, _, j in rel_jobs])):
        v = answer.parse(t) or {}
        if v.get("feeds"):
            r.setdefault("feeds", []).append({"from": i, "to": k, "why": clean(v.get("why")), "gate": clean(v.get("gate"))})
    for r in rows:
        r["programme"] = route_programme(r)
    for (r, _), t in zip(value_jobs, be.run([j for _, j in value_jobs])):
        by = {k["sid"]: k["card"] for k in r["kept"]}
        vals = (answer.parse(t) or {}).get("values") or []
        r["values"] = [v for v in vals if v.get("path") in by and found_in(v.get("quote"), all_text(by[v["path"]]))]
        r["values_unchecked"] = len(vals) - len(r["values"])
    return rows


def template_lines(r):
    """Paths with the same objective on other topics, shown as method templates, never as evidence for the topic."""
    if not r.get("templates"):
        return []
    L = ["", f"### How others did the same kind of study on other topics (method templates, not evidence for {', '.join(r['read']['topics'])})", ""]
    for k, c in enumerate(r["templates"], 1):
        L += render_card(f"T{k}", c, [c.get("topic", "")])
    return L


def report(rows, path, meta):
    Path(path).write_text(report_text(rows, meta), encoding="utf-8")


def report_text(rows, meta):
    L = [f"# BioCore advisor (study paths): {meta['version']}, model {meta.get('model', '')}, {meta['cards']} study paths, job {meta['job']}", ""]
    for r in rows:
        rd = r["read"]
        L += [f"## Q{r['q']}. {r['question']}", "",
              f"Read as: objective **{rd.get('objective')}**, main topic **{rd['topics'][0]}**" +
              (f" (searched as: {', '.join(rd['search_terms'])})" if rd.get("search_terms") else "") +
              (f", also {', '.join(rd['aspects'])}" if rd.get("aspects") else "") + f"; specifically: {rd.get('specific', '')}. "
              f"Organism: {', '.join(n for n in (rd.get('organism') or []) if (n or '').strip()) or 'none named'}"
              f" ({r['organism_cards']} study paths; {r['organism_note']}).", ""]
        if r.get("widened"):
            L += [f"*Few studies used the question's own words, so the search was widened to: {', '.join(r['widened'])}.*", ""]
        if not r["kept"]:
            why = "" if r.get("open_objective") else " with this objective (%s)" % rd.get("objective")
            L += ["**No study in our papers is on these topics%s.**" % why, ""]
            if r["other_objective"]:
                L += ["Closest studies, with a different objective (shown as such, not as an answer):"]
                for c in r["other_objective"]:
                    L += [f"- [{c['pmcid']}]({link(c['pmcid'])}) {c['objective']}, {c['approach']}: {c['title']}"]
            L += template_lines(r)
            if r.get("routes"):
                L += ["", "### For your case (from method templates and BioCore's suggestions)", ""]
                L += programme_lines(r)
                L += route_lines(r)
            L += [""]
            continue
        L += ["### What published studies did (each path from one paper)", ""]
        groups = {}
        for k in r["kept"]:
            c = k["card"]; groups.setdefault((c["approach"], c["outcome"]["direction"]), []).append(k)
        nt = len(rd["topics"])
        gkey = lambda ks: (-any(k["specific"] for k in ks), -max(len(k["covers"]) if k["covers"] else nt for k in ks), -len(ks))
        for (appr, dirn), ks in sorted(groups.items(), key=lambda x: gkey(x[1])):
            meas = traits.summary(TRAITS, [(k["sid"], k["card"]["outcome"]["measure"]) for k in ks])
            L += [f"- **{appr.replace('_', ' ')}** → {dirn.replace('_', ' ')}: {meas} — **{len(ks)} stud{'y' if len(ks) == 1 else 'ies'}**" +
                  (" (addresses the specific question)" if any(k["specific"] for k in ks) else "")]
            for k in ks:
                L += render_card(k["sid"], k["card"], k["covers"])
        if r.get("topic_not_shown"):
            L += ["", f"*{len(r['topic_not_shown'])} more paper(s) matched {rd['topics'][0]} only in a methods step and were left out.*"]
        if r.get("values"):
            ids = {k["sid"]: k["card"]["pmcid"] for k in r["kept"]}
            L += ["", "### Numbers the studies report", ""]
            L += [f"- **{v['value']}** ({v['path']}, {ids[v['path']]}) — \"{v['quote']}\"" for v in r["values"]]
        L += template_lines(r)
        L += ["", "### For your case", ""]
        L += programme_lines(r)
        L += route_lines(r)
        decide = list(dict.fromkeys(d for ro in r.get("routes", []) for d in ro["plan"].get("decide", [])))[:8]
        L += ["", "### What you must decide", ""] + [f"- {d}" for d in decide] + [""]
    return "\n".join(L)


def draft_lines(route, ids):
    """The design draft Biodes starts from for this route, each value with the studies it comes from."""
    dr = route.get("draft") or {}
    f, src = dr.get("fields", {}), dr.get("sources", {})
    names = {"design.chosen": "layout", "design.reps": "replicates", "experimental_unit": "treatments on",
             "measurement_unit": "measured on", "primary_outcome.name": "response",
             "assays": "simulate", "population.mating": "material", "organism": "organism",
             "analysis.goals": "analyse for", "analysis.primary_goal": "mainly"}
    cite = lambda xs: ", ".join(f"{x} ({ids[x]})" for x in xs)
    show = lambda v: ", ".join(v) if isinstance(v, list) else v
    bits = [f"{names[k]} **{show(v)}** ({cite(src.get(k, []))})" for k, v in f.items() if k in names]
    # germplasm carries a count and no names: Biodes names the levels itself, so there is nothing to list here
    lv = lambda x: ", ".join(x["levels"]) if x.get("levels") else f"{x.get('n_levels')} of them"
    bits += [f"{x['name']}{' (sampling times, not a treatment)' if x.get('role') == 'time' else ''}: "
             f"**{lv(x)}** ({cite([x['from']])}: \"{x['quote']}\")" for x in dr.get("factors", [])]
    # what no study on this route states: Biodes falls back to its own defaults for each of these, so two routes whose
    # papers are both silent end up with the same design. Saying which field is missing is what tells the reader (and
    # the next question) whether the route really described an experiment or only a result.
    missing = [label for key, label in (("experimental_unit", "what each treatment is applied to"),
                                        ("design.reps", "how many per group"), ("design.chosen", "the layout"))
               if key not in f]
    if not any(x.get("role") != "time" for x in dr.get("factors", [])):
        missing.append("what was varied between groups")
    if not bits:
        return ["", "*No study on this route states a design Biodes can start from (" + ", ".join(missing) +
                "): the design below is Biodes' own defaults.*"] if missing else []
    out = ["", "*Design draft for Biodes (from these studies):* " + "; ".join(bits)]
    if missing:
        out += ["", "*Not stated by any study on this route: " + ", ".join(missing) +
                " — Biodes uses its defaults for these, so check them.*"]
    if dr.get("other_organism"):
        out += ["", f"*No study on this route is on the organism you asked about: these values describe work in "
                    f"{dr['other_organism']}, so check the unit and the numbers before using them.*"]
    return out


def choose_routes(groups, rank, keep=3, ceiling=4):
    """The routes to show, best fit first. The number of studies in a group only orders the routes; it must not
    decide which ones exist. A question that named a mapping population found one, kept it, and then lost it to
    the cap because its group held one paper and the others held two, though it fitted the question exactly as
    well. So a group that ties the last one shown on fit is kept too, up to a ceiling."""
    ordered = sorted(groups.items(), key=lambda x: rank(x[1]))
    chosen = ordered[:keep]
    if chosen and len(ordered) > keep:
        tie = rank(chosen[-1][1])[:2]
        chosen = chosen + [g for g in ordered[keep:ceiling] if rank(g[1])[:2] == tie]
    return chosen


def is_name(v, limit=70):
    """Whether a card field holds a name or a clipped sentence. "Measured with" and the outcome's measure are
    names of things -- RNA-seq, grain yield, chlorophyll content -- under a schema limit of 80 characters, so a
    model that answers them with a sentence has it cut off mid-word: "Plant biomass, root architecture,
    phosphate concentration, and content were qu". A fragment like that tells a reader nothing and crowds out
    the real names beside it, so it is left out of the four lines. The card still carries it in full."""
    v = (v or "").strip()
    return 0 < len(v) <= limit


def route_shape(route, by, draft=None):
    """The four things a design has to settle, each read off this route's own cards: what is varied (the groups a
    study set against each other, else the draft's treatment factors), what it is run on (the population, else the
    unit a group was counted in), how it is measured (the assays) and what is read out (the outcome measured).
    Every value is a card's own words. A line with no card behind it is left out, never filled with a default, so
    two routes that really do differ read differently and a route with a gap says so by its silence."""
    # method templates are studies of another topic entirely, kept only to show how this kind of study is run. They
    # may donate method (what it is run on, how it is measured) and never biology: a template's readout is another
    # topic's trait, and listing it here answered "what do I measure" with kernel row number for a cold question.
    ids = [s for s in route["sids"] if s in by]
    only_templates = not ids
    if only_templates:
        ids = [s for s in route["tids"] if s in by]
    tech = {i: (by[i].get("techniques") or {}) for i in ids}
    grp = {i: (tech[i].get("groups") or {}) for i in ids}
    pop = {i: (tech[i].get("population") or {}) for i in ids}
    # one entry per study, not one per group name: two studies on a route often compare different things, and a
    # merged list of their group names would read as a single contrast no study ran
    varied = []
    for i in ids:
        lv = [clean(v) for v in dict.fromkeys(grp[i].get("compared") or []) if clean(v)] if grp[i].get("verified") else []
        if len(lv) >= 2:
            varied.append((i, " vs ".join(lv[:6])))
    if not varied:
        # field and breeding work records its contrast as a layout, not as groups; the draft has already read that
        varied = [(f.get("from"), f"{f['name']}: " + ", ".join(f.get("levels") or []))
                  for f in ((draft or {}).get("factors") or []) if f.get("role") != "time"]
    on = [(i, pop[i].get("name") or pop[i].get("kind")) for i in ids
          if pop[i].get("verified") and pop[i].get("kind") not in ("not_applicable", None)]
    on += [(i, grp[i].get("unit")) for i in ids if grp[i].get("verified")]
    how = [(i, a.get("name")) for i in ids for a in (tech[i].get("assays") or [])]
    read = [(i, (by[i].get("outcome") or {}).get("measure")) for i in ids if (by[i].get("outcome") or {}).get("verified")]
    out = []
    lines = [("What it is run on", on), ("How it is measured", how)] if only_templates else \
            [("What is varied", varied), ("What it is run on", on),
             ("How it is measured", how), ("What is read out", read)]
    for label, pairs in lines:
        seen, vals, src = set(), [], []
        for i, v in pairs:
            v = clean(v or "").strip()
            if not v or v.lower() in seen or v.lower() in ("not_stated", "not_applicable", "none", "other"):
                continue
            if not is_name(v):
                continue
            seen.add(v.lower())
            vals.append(v)
            if i and i not in src:
                src.append(i)
            if len(vals) >= 8:
                break
        if vals:
            out.append({"label": label, "values": vals, "from": src})
    return out


def route_material(route, by, material):
    """The population kinds the studies on this route worked with, and whether the person's own material is among
    them. What someone already has decides what they can run before any paper is consulted: 300 accessions are a
    panel with no cross behind them, so a route whose studies all validated single genes in transgenic lines is
    not a route they can take, however well it fits the topic. Said plainly as a difference, not as a verdict on
    what is achievable, because the person knows their material and we only know what the papers used."""
    kinds = []
    for sid in route["sids"]:
        k = ((by.get(sid) or {}).get("techniques") or {}).get("population") or {}
        if k.get("verified") and k.get("kind") and k["kind"] not in ("not_applicable", "not_stated"):
            kinds.append(k["kind"])
    kinds = list(dict.fromkeys(kinds))
    if not kinds or material in (None, "not_stated", "not_applicable") or material in kinds:
        return {"kinds": kinds, "differs": []}
    return {"kinds": kinds, "differs": kinds}


def material_lines(route, material):
    """One line when the route's studies worked with something other than what the person says they have."""
    d = (route.get("material") or {}).get("differs")
    if not d:
        return []
    say = lambda x: x.replace("_", " ")
    return [f"*You said you have {say(material)}. The studies on this route worked with "
            f"{', '.join(say(x) for x in d)}, so their design does not transfer to your material unchanged.*", ""]


def route_evidence(route, by):
    """How much of this route's design the papers actually recorded. Not a verdict on the science: a route can rest
    on an excellent paper that simply never states its layout. It separates a route Biodes can start from a route
    that would be almost entirely Biodes's defaults, so two routes shown side by side are not read as equally well
    supported. Every count is of fields already computed, so nothing here is judged a second time."""
    dr = route.get("draft") or {}
    # the response is set for every route that has any outcome at all, so it says nothing about the design
    fields = [k for k in (dr.get("fields") or {}) if k != "primary_outcome.name"]
    steps = ((route.get("plan") or {}).get("steps")) or []
    own = [st for st in steps if st.get("serves", True)
           and [x for x in st.get("from") or [] if not x.startswith("T")]]
    why = []
    if len(route.get("shape") or []) < 2:
        why.append("the papers record fewer than two of the four things a design settles")
    if not fields:
        why.append("no study on it states a unit, a replicate count or a layout")
    if not own:
        why.append("no step on it comes from a study of this topic that is not optional")
    return {"lines": len(route.get("shape") or []), "fields": len(fields), "own_steps": len(own),
            "steps": len(steps), "thin": why}


def route_aspects(route, kept, aspects):
    """Which parts of the question beside its main topic ("GWAS", "mapping population") the studies on this route
    actually work on. Nothing is judged here: when each card was kept the judge already recorded which aspects it
    covers, and a card that covers every topic covers them all. So this reads a field, and no word of the question
    is matched against any word of a paper."""
    by = {k["sid"]: k for k in kept}
    out = []
    for sid in route["sids"]:
        k = by.get(sid)
        if k:
            out += list(aspects) if k["covers"] is None else [x for x in k["covers"] if x in aspects]
    return list(dict.fromkeys(out))


def aspect_lines(route):
    """Said only when another route of the same question does cover the part this one misses. An aspect no study
    covers is the question's gap, not this route's fault, and is reported once for the question instead."""
    miss = (route.get("misses") or [])
    if not miss:
        return []
    return [f"*No study on this route works on the {', '.join(miss)} part of your question, though studies on "
            f"another route below do. This route cannot give you that part.*", ""]


def evidence_lines(ev):
    """Said once, under the four lines, when a route is mostly defaults: the alternative is a reader taking it for
    the equal of a route built from a study that recorded its whole design."""
    if not (ev or {}).get("thin"):
        return []
    return [f"*Thin route: {'; '.join(ev['thin'])}. Most of the design below would be Biodes's own defaults rather "
            f"than anything a study did, so weigh it against the fuller routes above.*", ""]


def shape_brief(ro):
    """A route's four lines as plain text, for the judge that decides whether two routes are stages or alternatives."""
    return "\n".join(f"{x['label']}: " + "; ".join(x["values"]) for x in ro.get("shape") or []) or "(nothing recorded)"


def route_programme(r):
    """Routes ordered as stages of one study, when one route's readout is the next one's material. Empty when they
    are alternatives: the researcher then picks one, and one budget spread over all of them underpowers each. A
    pair judged to feed both ways contradicts itself and is dropped; a cycle is not a programme."""
    edges = {(e["from"], e["to"]): e for e in r.get("feeds") or []}
    edges = {k: v for k, v in edges.items() if (k[1], k[0]) not in edges}
    left = sorted({i for k in edges for i in k})
    if len(left) < 2:
        return []
    order = []
    while left:
        free = [i for i in left if not any(a in left for a, b in edges if b == i)]
        if not free:
            return []
        order += free
        left = [i for i in left if i not in free]
    into = lambda i: next((edges[k] for k in edges if k[1] == i), {})
    return [{"route": i, "approach": r["routes"][i]["approach"],
             "why": into(i).get("why", ""), "gate": into(i).get("gate", "")} for i in order]


def programme_lines(r):
    """The routes as one ordered study when they chain, or a line saying they are alternatives when they do not."""
    p = r.get("programme") or []
    if len(r.get("routes") or []) < 2:
        return []
    if not p:
        return (([f"*No study found works on the {', '.join(r['aspects_uncovered'])} part of your question, so no "
                  f"route below can answer that part.*", ""] if r.get("aspects_uncovered") else []) +
                ["*No route's readout feeds another's material, so these are alternatives rather than stages: pick "
                "one. Splitting one budget across them divides the replicates and leaves every one of them weaker "
                "than the same budget spent on a single route.*", ""])
    L = ["#### These routes are stages of one study, not alternatives", "",
         "One route's readout is the next one's material, so they run in order. Each gate is BioCore's own wording, "
         "not a paper's: it is what the stage before has to produce for this one to be worth running.", ""]
    for k, st in enumerate(p, 1):
        L += [f"{k}. **Route {chr(65 + st['route'])}: {st['approach'].replace('_', ' ')}**" +
              (f" — {st['why']}" if st.get("why") else "")]
        if st.get("gate"):
            L += [f"    - Run it only if: {st['gate']}"]
    L += ["", "Design and run the first stage before designing the next: its result is what the next stage is run "
          "on, so a design for stage 2 written now would be guessing at its own material.", ""]
    return L


def shape_lines(shape):
    """The four lines above a route's plan, so two routes can be told apart without reading both plans."""
    if not shape:
        return []
    return ["*What this route comes down to, in the studies' own words:*", ""] +            [f"- **{s['label']}:** " + "; ".join(s["values"]) +
            (f" *({', '.join(s['from'])})*" if s["from"] else "") for s in shape] + [""]


def route_lines(r):
    """One short plan per route (approach), each step with the paths it comes from."""
    ids = {**{k["sid"]: k["card"]["pmcid"] for k in r["kept"]}, **{t: c["pmcid"] for t, c in r.get("template_ids", {}).items()}}
    L = []
    for n, route in enumerate(r.get("routes", [])):
        based = ", ".join(route["sids"]) or "method templates " + ", ".join(route["tids"])
        L += [f"**Route {chr(65 + n)}: {route['approach'].replace('_', ' ')}** (based on {based})", ""]
        L += shape_lines(route.get("shape") or [])
        L += evidence_lines(route.get("evidence"))
        L += aspect_lines(route)
        L += material_lines(route, r["read"].get("material"))
        for k, st in enumerate(route["plan"]["steps"], 1):
            src = ", ".join(f"{s} ({ids[s]}{', method template' if s.startswith('T') else ''})" for s in st["from"]) or "BioCore's suggestion"
            L += [f"{k}. {st['step']} *({src})*" + ("" if st.get("serves", True) else " — *optional: serves the cited study's own aim more than your question*")
                  + (f" — *{', '.join(st['loose'])}: not in the cited study, so BioCore wrote it; check it*" if st.get("loose") else "")]
        if not route["plan"]["steps"]:
            L += ["(no concrete step could be drawn from these studies)"]
        L += draft_lines(route, ids)
        L += [""]
    return L


def route_markdown(r, ro, n):
    """One route on its own, for a tab in BioCore: its plan and draft, what to decide, then the studies it rests on."""
    L = route_lines(dict(r, routes=[ro]))
    if L:
        L[0] = L[0].replace("**Route A:", f"**Route {chr(65 + n)}:", 1)
    decide = ro["plan"].get("decide", [])
    if decide:
        L += ["#### What you must decide", ""] + [f"- {d}" for d in decide] + [""]
    kept = {k["sid"]: k for k in r["kept"]}
    if ro["sids"]:
        L += ["#### The studies this route comes from", ""]
        for sid in ro["sids"]:
            L += render_card(sid, kept[sid]["card"], kept[sid]["covers"])
    elif ro["tids"]:
        L += ["#### Method templates this route comes from (same kind of study, another topic)", ""]
        for t in ro["tids"]:
            L += render_card(t, r["template_ids"][t], [])
    return "\n".join(L)



class Fake:
    def run(self, jobs):
        out = []
        for _, u, sc in jobs:
            if sc is READ_SCHEMA:
                out.append(json.dumps({"organism": ["maize"], "objective": "test_treatment", "main_topic": "nitrogen", "aspects": [],
                                       "specific": "N rate", "asks_for_value": True, "also_objective": "none", "search_terms": []}))
            elif "same_objective" in sc.get("properties", {}):
                out.append(json.dumps({"same_objective": "test_treatment" in u, "covers_main_topic": True, "covers_aspects": [],
                                       "topic_quote": "nitrogen", "answers_specific": True}))
            elif sc is DRAFT_SCHEMA:
                out.append(json.dumps({"factors": [{"name": "nitrogen rate", "levels": ["0", "150", "999"], "from": "S1", "quote": "yield"},
                                                   {"name": "made up", "levels": ["a", "b"], "from": "S9", "quote": "x"}],
                                       "experimental_unit": {"value": "plot", "from": "S1", "quote": "plot"},
                                       "measurement_unit": {"value": "ear", "from": "S1", "quote": "invented ear"},
                                       "replicates": {"value": "4", "from": "S1", "quote": "yield"}}))
            elif sc is RELATION_SCHEMA:
                out.append(json.dumps({"feeds": False, "why": "", "gate": ""}))
            elif sc is VALUE_SCHEMA:
                out.append(json.dumps({"values": [{"path": "S1", "value": "yield", "quote": "yield"},
                                                  {"path": "S1", "value": "999 kg", "quote": "999 kg/ha invented"}]}))
            elif sc is PLAN_SCHEMA:
                out.append(json.dumps({"steps": [{"step": "grow B73 at two N rates", "from": ["S1"]}, {"step": "add a drought factor", "from": ["S1"]},
                                                 {"step": "Experimental design", "from": []}], "decide": ["N rates"]}))
            else:
                out.append(json.dumps({"in_path": "drought" not in u, "has_value": "Experimental design" not in u, "serves_question": "drought" not in u}))
        return out


if __name__ == "__main__":
    main()
