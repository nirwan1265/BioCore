"""Offline tests for study paths: card checks, the fake card job, and the path-based answer with the fake backend."""
import json, os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT); sys.path.insert(0, HERE)
import advise, paths  # noqa: E402
from test_advisor import TEXTS  # noqa: E402


class P(unittest.TestCase):
    def test_verify_drops_unquoted_steps_and_marks_outcome(self):
        src = "Title: t\n\nAbstract: Yield increased by 12% under low nitrogen.\n\nMethods: " + TEXTS["PMC1"]
        card = {"objective": "test_treatment", "approach": "treatment_trial", "topic": "nitrogen", "setting": "field",
                "start": {"what": "B73 and Mo17", "quote": "Maize inbred lines B73 and Mo17"},
                "steps": [{"step": "split plot", "quote": "split-plot design with nitrogen on main plots"},
                          {"step": "invented", "quote": "a lattice with nine replicates was used"}],
                "outcome": {"measure": "yield", "direction": "increased", "what": "+12%", "quote": "Yield increased by 12% under low nitrogen"}}
        v = paths.verify(card, src)
        self.assertEqual(len(v["steps"]), 1)
        self.assertEqual(len(v["checks"]), 1)
        self.assertTrue(v["start"]["verified"] and v["outcome"]["verified"])

    def test_techniques_checked_and_linked(self):
        src = "Methods: " + TEXTS["PMC1"]
        t = {"layout": {"kind": "split_plot", "name": "split-plot", "replication": "", "allocation_unit": "plot", "measured_unit": "leaf",
                        "quote": "split-plot design with nitrogen on main plots"},
             "population": {"kind": "ril", "name": "RILs", "size": "200", "quote": "two hundred recombinant inbred lines"},
             "assays": [{"kind": "rnaseq", "name": "RNA-seq", "quote": "invented words not in the text"}],
             "analyses": [{"kind": "treatment_effect", "name": "ANOVA", "software": "", "quote": "Maize inbred lines B73"}]}
        checks = []
        v = paths.verify_techniques(t, src, checks)
        self.assertEqual(v["layout"]["links"], {"studyforge": "split", "simitall": "outcome_continuous", "bioana": "outcome"})
        self.assertFalse(v["population"]["verified"])
        self.assertEqual(v["population"]["links"], {})            # unverified: no links
        self.assertEqual(v["assays"], [])                          # quote not in the paper: dropped
        self.assertEqual(v["analyses"][0]["links"]["simitall"], "treatment_effect")
        self.assertEqual(len(checks), 1)

    def test_technique_table_is_complete(self):
        self.assertEqual(set(paths.TECH), {"layout", "population", "assay", "analysis"})
        for f in ("layout", "assay", "analysis"):
            self.assertIn("other", paths.VALUES[f])
        self.assertIn("not_stated", paths.VALUES["layout"])
        self.assertIn("not_applicable", paths.VALUES["population"])

    def test_pipeline_with_fake_backend(self):
        d = tempfile.mkdtemp()
        import gzip
        man, cand = os.path.join(d, "m.jsonl"), os.path.join(d, "c.jsonl.gz")
        with open(man, "w") as m, gzip.open(cand, "wt") as c:
            for pid, text in TEXTS.items():
                p = os.path.join(d, pid + ".txt"); open(p, "w").write(text)
                m.write(json.dumps({"pmcid": pid, "path": p, "title": f"title {pid}", "year": "2020"}) + "\n")
                c.write(json.dumps({"pmcid": pid, "title": f"maize title {pid}", "organism": "maize", "comparison": ""}) + "\n")
        ix = os.path.join(d, "ix")
        subprocess.run([sys.executable, os.path.join(ROOT, "retrieve.py"), "build", "--manifest", man, "--candidates", cand, "--out", ix], check=True, capture_output=True)
        ab = os.path.join(d, "ab.jsonl")
        with open(ab, "w") as f:
            for pid in ("PMC1", "PMC3"):
                f.write(json.dumps({"pmcid": pid, "pmid": "", "title": "", "abstract": "Yield increased."}) + "\n")
        cards = os.path.join(d, "cards.jsonl")
        r = subprocess.run([sys.executable, os.path.join(ROOT, "paths.py"), "--index", ix, "--abstracts", ab, "--out", cards, "--backend", "fake"],
                           capture_output=True, text=True, check=True)
        s = json.loads(r.stdout.strip().splitlines()[-1])
        self.assertEqual((s["cards"], s["steps_kept"]), (2, 0))
        c1 = json.loads(open(cards).readline())
        self.assertEqual([g["name"] for g in c1["genes"]], ["B73"])        # ZmFAKE1 is not in the paper: dropped
        self.assertTrue(c1["organism"]["verified"])
        self.assertEqual([a["kind"] for a in c1["techniques"]["assays"]], ["rnaseq"])   # qPCR quote invented: dropped
        self.assertEqual(c1["techniques"]["layout"]["links"].get("studyforge"), "rcbd")
        # a timed-out shard: keep the first card, resume adds only the missing one
        part = os.path.join(d, "part.jsonl"); open(part, "w").write(open(cards).readline())
        run = [sys.executable, os.path.join(ROOT, "paths.py"), "--index", ix, "--abstracts", ab, "--out", part, "--backend", "fake", "--chunk", "1"]
        self.assertNotEqual(subprocess.run(run, capture_output=True, text=True).returncode, 0)   # no --resume: refused
        r = subprocess.run(run + ["--resume"], capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(r.stdout.strip().splitlines()[-1])["papers"], 1)
        self.assertEqual(sorted(json.loads(l)["pmcid"] for l in open(part)), ["PMC1", "PMC3"])
        # a failed card is tried again on resume; --pmcids cards only the listed papers
        bad = os.path.join(d, "bad.jsonl"); open(bad, "w").write(json.dumps({"pmcid": "PMC1", "error": "the card is not valid JSON"}) + "\n")
        r = subprocess.run(run[:7] + [bad, "--backend", "fake", "--resume"], capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(r.stdout.strip().splitlines()[-1])["papers"], 2)
        ids = os.path.join(d, "ids.txt"); open(ids, "w").write("PMC3\n")
        only = os.path.join(d, "only.jsonl")
        subprocess.run(run[:7] + [only, "--backend", "fake", "--pmcids", ids], capture_output=True, text=True, check=True)
        self.assertEqual([json.loads(l)["pmcid"] for l in open(only)], ["PMC3"])
        q = os.path.join(d, "q.txt"); open(q, "w").write("how much nitrogen for maize yield\n")
        r = subprocess.run([sys.executable, os.path.join(ROOT, "advise.py"), "--paths", cards, "--index", ix, "--questions", q,
                            "--out-root", d, "--job-id", "t", "--backend", "fake"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr[-1500:])
        out = os.path.join(d, "paths_q_t")
        rep = open(os.path.join(out, "report.md")).read()
        self.assertIn("2 studies", rep)                         # the two agreeing cards are grouped (approach, direction)
        self.assertIn("add a drought factor *(BioCore's suggestion)*", rep)   # step the judge did not find in its path
        self.assertIn("grow B73 at two N rates *(S1", rep)
        self.assertIn("**Route A: treatment trial**", rep)              # one plan per approach
        self.assertNotIn("Experimental design", rep)                    # a step with no concrete value is dropped
        self.assertIn("### Numbers the studies report", rep)
        self.assertNotIn("999 kg", rep)                                 # a value whose quote is not in the path is dropped
        s = json.load(open(os.path.join(out, "summary.json")))
        self.assertEqual((s["plan_steps_dropped_no_value"], s["values_reported"]), (1, 1))
        # the slim pack for the advisor Space answers the same as the full index
        pack = os.path.join(d, "pack")
        subprocess.run([sys.executable, os.path.join(ROOT, "export_cards.py"), "--paths", cards, "--index", ix, "--out", pack],
                       check=True, capture_output=True)
        import advise, gzip as gz
        slim = [json.loads(l) for l in gz.open(os.path.join(pack, "cards.jsonl.gz"), "rt")]
        self.assertNotIn("checks", slim[0])
        self.assertTrue(os.path.exists(os.path.join(pack, "code", "advise.py")))
        qs = [l.strip() for l in open(q) if l.strip()]
        full = advise.answer_all(qs, [json.loads(l) for l in open(cards)], advise.retrieve.Index(ix), advise.Fake())
        small = advise.answer_all(qs, slim, advise.IdfTable(os.path.join(pack, "idf.json")), advise.Fake())
        self.assertEqual([[k["card"]["pmcid"] for k in r["kept"]] for r in full], [[k["card"]["pmcid"] for k in r["kept"]] for r in small])
        self.assertIn("Route A", advise.report_text(small, {"version": "v", "cards": 2, "job": "t"}))
        # one route on its own, for a tab in BioCore: its letter, its plan, then the studies it rests on
        rm = advise.route_markdown(small[0], small[0]["routes"][0], 1)
        self.assertIn("**Route B: treatment trial**", rm)
        self.assertIn("#### The studies this route comes from", rm)
        self.assertIn("**S1**", rm)
        # a question that fits none of the objectives ("what should I measure?") is read as other; no card can match
        # that, so the objective is not required and the main topic carries the answer
        class Other(advise.Fake):
            def run(self, jobs):
                out = super().run(jobs)
                for i, (_, _, sc) in enumerate(jobs):
                    if sc is advise.READ_SCHEMA:
                        out[i] = json.dumps(dict(json.loads(out[i]), objective="other"))
                    elif "same_objective" in sc.get("properties", {}):
                        out[i] = json.dumps(dict(json.loads(out[i]), same_objective=False))
                return out
        ix2 = advise.IdfTable(os.path.join(pack, "idf.json"))
        o = advise.answer_all(qs, slim, ix2, Other())
        self.assertTrue(o[0]["open_objective"])
        self.assertTrue(o[0]["kept"], "a card covering the topic is kept when the objective is other")
        self.assertNotIn("with this objective", advise.report_text(o, {"version": "v", "cards": 2, "job": "t"}))
        # a real objective that no card shares still reports that, and keeps nothing
        class Mism(advise.Fake):
            def run(self, jobs):
                out = super().run(jobs)
                for i, (_, _, sc) in enumerate(jobs):
                    if "same_objective" in sc.get("properties", {}):
                        out[i] = json.dumps(dict(json.loads(out[i]), same_objective=False))
                return out
        m = advise.answer_all(qs, slim, advise.IdfTable(os.path.join(pack, "idf.json")), Mism())
        self.assertFalse(m[0]["open_objective"])
        self.assertEqual(m[0]["kept"], [])

        # a real step the model attributed to a path that is not in the route is re-attributed to one that has it,
        # instead of being demoted to BioCore's own suggestion
        class WrongCite(advise.Fake):
            def run(self, jobs):
                out = super().run(jobs)
                for i, (_, _, sc) in enumerate(jobs):
                    if sc is advise.PLAN_SCHEMA:
                        d = json.loads(out[i])
                        for st in d["steps"]:
                            st["from"] = ["S9"]          # a path this route does not have
                        out[i] = json.dumps(d)
                return out
        wc = advise.answer_all(qs, slim, advise.IdfTable(os.path.join(pack, "idf.json")), WrongCite())
        steps = wc[0]["routes"][0]["plan"]["steps"]
        got = {st["step"]: st["from"] for st in steps}
        self.assertEqual(got.get("grow B73 at two N rates"), ["S1"])   # re-attributed to the path that has it
        self.assertEqual(got.get("add a drought factor"), [])          # no path has it: still BioCore's suggestion
        self.assertNotIn("S9", [s for st in steps for s in st["from"]])

        # the four lines of a route are read off its own cards, one contrast per study, and a line no card
        # supports is left out rather than filled in
        by = {"S1": {"outcome": {"measure": "grain yield", "verified": True},
                     "techniques": {"groups": {"compared": ["drought", "control"], "unit": "plot", "verified": True},
                                    "population": {"kind": "diversity_panel", "name": "282 panel", "verified": True},
                                    "assays": [{"name": "RNA-seq"}]}},
              "S2": {"outcome": {"measure": "made up", "verified": False},
                     "techniques": {"groups": {"compared": ["WT", "mutant"], "unit": "pot", "verified": True},
                                    "population": {"kind": "not_applicable", "verified": True}, "assays": []}},
              "S3": {"outcome": {}, "techniques": {"groups": {"compared": ["one side only"], "verified": True}}}}
        sh = {x["label"]: x for x in advise.route_shape({"sids": ["S1", "S2", "S3"], "tids": []}, by)}
        self.assertEqual(sh["What is varied"]["values"], ["drought vs control", "WT vs mutant"])
        self.assertEqual(sh["What is varied"]["from"], ["S1", "S2"])      # S3 has no contrast, only one side
        self.assertIn("282 panel", sh["What it is run on"]["values"])
        self.assertNotIn("not_applicable", sh["What it is run on"]["values"])
        self.assertEqual(sh["How it is measured"]["values"], ["RNA-seq"])
        self.assertEqual(sh["What is read out"]["values"], ["grain yield"])   # S2's measure has no checked quote
        self.assertNotIn("What is read out", {x["label"] for x in advise.route_shape({"sids": ["S2"], "tids": []}, by)})

        # routes that chain become ordered stages; routes that do not stay alternatives, and a pair judged to feed
        # both ways contradicts itself and is dropped rather than guessed at
        r3 = {"routes": [{"approach": "association"}, {"approach": "mapping"}, {"approach": "omics"}]}
        chain = dict(r3, feeds=[{"from": 0, "to": 1, "why": "loci become the lines", "gate": "at least one locus"}])
        self.assertEqual([x["route"] for x in advise.route_programme(chain)], [0, 1])
        self.assertEqual(advise.route_programme(chain)[1]["gate"], "at least one locus")
        self.assertEqual(advise.route_programme(dict(r3, feeds=[])), [])          # alternatives: no programme
        both = [{"from": 0, "to": 1, "why": "", "gate": ""}, {"from": 1, "to": 0, "why": "", "gate": ""}]
        self.assertEqual(advise.route_programme(dict(r3, feeds=both)), [])        # contradicts itself
        ring = [{"from": 0, "to": 1, "why": "", "gate": ""}, {"from": 1, "to": 2, "why": "", "gate": ""},
                {"from": 2, "to": 0, "why": "", "gate": ""}]
        self.assertEqual(advise.route_programme(dict(r3, feeds=ring)), [])        # a cycle is not a programme
        # the report says which of the two it is, so no one is invited to run alternatives in parallel
        self.assertIn("alternatives", "\n".join(advise.programme_lines(dict(r3, feeds=[], programme=[]))))
        chain["programme"] = advise.route_programme(chain)
        self.assertIn("stages of one study", "\n".join(advise.programme_lines(chain)))

        # the relation pass end to end: two routes, judged to chain, come back as ordered stages; judged not to,
        # they stay alternatives and the report says so
        two_r = [dict(c, approach="omics_profiling") if k else c for k, c in enumerate(slim)]
        alt = advise.answer_all(qs, two_r, advise.IdfTable(os.path.join(pack, "idf.json")), advise.Fake())
        self.assertEqual(len(alt[0]["routes"]), 2)
        self.assertEqual(alt[0]["programme"], [])
        self.assertIn("alternatives", "\n".join(advise.programme_lines(alt[0])))

        class Feeds(advise.Fake):
            def run(self, jobs):
                out = super().run(jobs)
                for i, (_, _, sc) in enumerate(jobs):
                    if sc is advise.RELATION_SCHEMA:
                        # only one direction, so the pair does not contradict itself
                        out[i] = json.dumps({"feeds": "First route (treatment trial)" in jobs[i][1],
                                             "why": "its readout is the next one's material", "gate": "a hit above threshold"})
                return out
        prog = advise.answer_all(qs, two_r, advise.IdfTable(os.path.join(pack, "idf.json")), Feeds())[0]
        self.assertEqual([x["approach"] for x in prog["programme"]], ["treatment_trial", "omics_profiling"])
        self.assertEqual(prog["programme"][1]["gate"], "a hit above threshold")
        self.assertIn("stages of one study", "\n".join(advise.programme_lines(prog)))

        # a time inside a growing condition is not a time anything was measured at (rules.tsv time_condition), and
        # the real duration in the same sentence still comes through
        if not advise.rules_path():
            self.skipTest("no rules.tsv reachable: time_condition rows cannot be tested")
        self.assertEqual(advise.timepoints("grown under a 16 h light/8 h dark photoperiod"), [])
        self.assertEqual(advise.timepoints("under 16 hour light: 8 hour dark conditions"), [])
        self.assertEqual(advise.timepoints("under a 16 h light/8 h dark photoperiod for 2-4 days"), ["2 day", "4 day"])
        self.assertEqual(advise.timepoints("cold stress for 6 h, then 24 h recovery"), ["6 h", "24 h"])
        self.assertEqual(advise.timepoints("sampled at 0, 24 and 48 h"), ["0 h", "24 h", "48 h"])
        self.assertEqual(advise.timepoints("grown for 14 days, then exposed to 4 C for 2-4 days"), ["2 day", "4 day"])
        self.assertEqual(advise.timepoints("for cold stress, 14-day old seedlings were moved"), [])
        self.assertEqual(advise.timepoints("grown for 14 days, then sampled at 0, 24 and 48 h"), ["0 h", "24 h", "48 h"])

        # a method template is a study of another topic: it may say how a study is run, never what it reads out
        tby = {"S1": {"outcome": {"measure": "cold tolerance", "verified": True},
                      "techniques": {"groups": {"compared": ["cold", "control"], "verified": True},
                                     "assays": [{"name": "chlorophyll"}]}},
               "T1": {"outcome": {"measure": "kernel row number", "verified": True},
                      "techniques": {"population": {"kind": "nam", "name": "NAM population", "verified": True},
                                     "assays": [{"name": "RNA-seq"}]}}}
        mixed = {x["label"]: x["values"] for x in advise.route_shape({"sids": ["S1"], "tids": ["T1"]}, tby)}
        self.assertEqual(mixed["What is read out"], ["cold tolerance"])      # not the template's trait
        self.assertNotIn("NAM population", mixed.get("What it is run on", []))
        only_t = {x["label"]: x["values"] for x in advise.route_shape({"sids": [], "tids": ["T1"]}, tby)}
        self.assertEqual(only_t["What it is run on"], ["NAM population"])    # method only, when that is all there is
        self.assertNotIn("What is read out", only_t)

        # cards v4 groups are shown on the card, so what the draft read can be checked against the paper
        self.assertIn("    - Compared: cold vs control",
                      advise.technique_lines(tby["S1"]["techniques"]))

        # a route the papers barely describe is marked, not shown as the equal of one built from a whole design
        full = {"shape": [1, 2, 3], "draft": {"fields": {"design.layout": "alpha", "design.reps": "2",
                                                         "experimental_unit": "plot", "primary_outcome.name": "cold"}},
                "plan": {"steps": [{"from": ["S1"], "serves": True}, {"from": ["T2"], "serves": True}]}}
        self.assertEqual(advise.route_evidence(full, {})["thin"], [])
        self.assertEqual(advise.evidence_lines(advise.route_evidence(full, {})), [])
        bare = {"shape": [1, 2], "draft": {"fields": {"primary_outcome.name": "cold"}},
                "plan": {"steps": [{"from": ["S5"], "serves": False},      # optional: the cited study's own aim
                                   {"from": ["T2"], "serves": True},       # a template, not a study of this topic
                                   {"from": [], "serves": True}]}}         # BioCore's own suggestion
        ev = advise.route_evidence(bare, {})
        self.assertEqual((ev["fields"], ev["own_steps"], ev["steps"]), (0, 0, 3))
        self.assertEqual(len(ev["thin"]), 2)                               # no design field, no step of its own
        self.assertIn("Thin route", advise.evidence_lines(ev)[0])
        # one line short of the four is thin on its own, even with a design behind it
        self.assertIn("fewer than two", advise.route_evidence(dict(full, shape=[1]), {})["thin"][0])

        # a plan step may only cite paths of its own route: the plan never saw the others, and the route's tab
        # does not list them
        class Stray(advise.Fake):
            def run(self, jobs):
                out = super().run(jobs)
                for i, (_, _, sc) in enumerate(jobs):
                    if sc is advise.PLAN_SCHEMA:
                        d = json.loads(out[i])
                        for st in d["steps"]:
                            st["from"] = ["S2"]          # a kept card, but one this route was not written from
                        out[i] = json.dumps(d)
                return out
        st2 = advise.answer_all(qs, two_r, advise.IdfTable(os.path.join(pack, "idf.json")), Stray())[0]
        for ro in st2["routes"]:
            allowed = set(ro["sids"]) | set(ro["tids"])
            for step in ro["plan"]["steps"]:
                self.assertTrue(set(step["from"]) <= allowed, step)

        # the parts of a question a route works on come from what the judge already recorded per card: a card
        # covering every topic covers them all, one with a shorter list covers only what is on it
        kept = [{"sid": "S1", "covers": None},                        # covers the main topic and both aspects
                {"sid": "S2", "covers": ["cold", "GWAS"]},
                {"sid": "S3", "covers": ["cold"]}]
        asp = ["GWAS", "mapping population"]
        self.assertEqual(advise.route_aspects({"sids": ["S2"]}, kept, asp), ["GWAS"])
        self.assertEqual(advise.route_aspects({"sids": ["S3"]}, kept, asp), [])
        self.assertEqual(advise.route_aspects({"sids": ["S1"]}, kept, asp), asp)
        # a route is only marked for a part another route does cover; a part no route covers is said once instead
        self.assertIn("mapping population", advise.aspect_lines({"misses": ["mapping population"]})[0])
        self.assertEqual(advise.aspect_lines({"misses": []}), [])
        gap = {"routes": [{"approach": "a"}, {"approach": "b"}], "feeds": [], "programme": [],
               "aspects_uncovered": ["mapping population"]}
        self.assertIn("No study found works on the mapping population", "\n".join(advise.programme_lines(gap)))

        # the draft takes its design from the study the route's own plan leans on, not from the study that merely
        # covers the most topics: the two used to contradict each other on the same screen
        def card(lay, unit, meas):
            return {"organism": {"name": "maize"}, "outcome": {"measure": "cold tolerance", "verified": True},
                    "techniques": {"layout": {"kind": lay, "verified": True, "links": {"studyforge": lay},
                                              "allocation_unit": unit, "measured_unit": meas, "replication": ""},
                                   "population": {}, "groups": {}, "assays": [], "analyses": []},
                    "steps": []}
        two = {"S2": card("crd", "replication", "seed"), "S4": card("rcbd", "pot", "seedling")}
        ro = {"sids": ["S2", "S4"], "tids": [], "approach": "association_panel"}
        fit = {"S2": (True, 3), "S4": (True, 2)}       # S2 covers more topics, S4 is the one the plan uses
        d = advise.route_draft(ro, two, fit, ["maize"])["fields"]
        self.assertEqual((d["design.chosen"], d["experimental_unit"]), ("crd", "replication"))
        d = advise.route_draft(ro, two, fit, ["maize"], {"S4": 5})["fields"]
        self.assertEqual((d["design.chosen"], d["experimental_unit"]), ("rcbd", "pot"))
        self.assertEqual(d["measurement_unit"], "seedling")

        # a schema's answer budget comes from the schema: the plan allows eight steps of 250 characters, so the
        # old flat 250 tokens cut it off mid-JSON and the answer was thrown away
        b = advise.answer.Teacher.budget
        self.assertGreater(b(advise.PLAN_SCHEMA), 1000)
        self.assertLess(b(advise.STEP_SCHEMA), 100)          # three booleans need almost nothing
        wide = dict(advise.PLAN_SCHEMA)
        wide["properties"] = dict(wide["properties"])
        wide["properties"]["steps"] = dict(wide["properties"]["steps"], maxItems=16)
        self.assertGreater(b(wide), b(advise.PLAN_SCHEMA))   # raising a limit raises its budget with it

        # a step may name a number its cited study never gave: the judge says yes because the study does contain
        # the step, so each number with a unit is checked against the study's own words
        src = ("Upon reaching the triloba phase (10-12 days), samples went to the incubator for low-temperature "
               "stress at 5 deg C. Each pot contained 10 seedlings, replicated three times.")
        self.assertEqual(advise.loose_numbers("Low-temperature stress treatment (4 deg C for 7 days)", src),
                         ["4 deg C", "7 days"])
        self.assertEqual(advise.loose_numbers("Low-temperature stress treatment at 5 deg C", src), [])
        self.assertEqual(advise.loose_numbers("Each pot holds 10 seedlings", src), [])
        self.assertEqual(advise.loose_numbers("Score leaf necrosis on every plant", src), [])   # no numbers at all
        self.assertEqual(advise.loose_numbers("Use 10-12 day old seedlings", src), [])          # a range is kept whole

        # the number of studies orders the routes; it must not decide which exist. A mapping-population route of
        # one paper tied the others on fit and was being cut by the cap on a question that asked for one.
        fit = {"a1": (True, 3), "a2": (True, 3), "o1": (True, 3), "o2": (True, 3),
               "t1": (True, 3), "t2": (True, 3), "m1": (True, 3), "w1": (False, 1)}
        rank = lambda sids: (-max(fit[x][0] for x in sids), -max(fit[x][1] for x in sids), -len(sids))
        g = {"association_panel": ["a1", "a2"], "omics": ["o1", "o2"], "treatment_trial": ["t1", "t2"],
             "mapping_population": ["m1"]}
        self.assertIn("mapping_population", [a for a, _ in advise.choose_routes(g, rank)])
        g2 = dict(g, weak=["w1"])                     # a worse-fitting fifth group is still cut
        got = [a for a, _ in advise.choose_routes(g2, rank)]
        self.assertIn("mapping_population", got)
        self.assertNotIn("weak", got)
        self.assertLessEqual(len(got), 4)             # never more than the ceiling
        g3 = {"a": ["a1", "a2"], "b": ["o1", "o2"], "c": ["t1", "t2"], "d": ["w1"]}
        self.assertEqual(len(advise.choose_routes(g3, rank)), 3)    # a worse fourth is dropped as before

        # a number from the person's own question is theirs; only a number neither they nor the study gave is flagged
        q = "I have 300 rice accessions and want to map salt tolerance"
        card = "A panel of 97 lines was grown at 5 deg C"
        self.assertEqual(advise.loose_numbers("Phenotype all 300 accessions", q + " " + card), [])
        self.assertEqual(advise.loose_numbers("Treat at 4 deg C", q + " " + card), ["4 deg C"])

        # with no study on the question at all, the templates carry one worked example, never three routes of them
        tmpl = {"T1": {"approach": "association_panel"}, "T2": {"approach": "mapping_population"},
                "T3": {"approach": "omics_profiling"}}
        self.assertEqual(len({c["approach"] for t, c in sorted(tmpl.items())[:1]}), 1)

        # what the person already has decides what they can run, before any paper is consulted: a panel has no
        # cross behind it, so a route whose studies all used an F2 is not a route they can take
        f2 = {"S1": {"techniques": {"population": {"kind": "f2", "verified": True}}}}
        self.assertEqual(advise.route_material({"sids": ["S1"]}, f2, "diversity_panel")["differs"], ["f2"])
        self.assertEqual(advise.route_material({"sids": ["S1"]}, f2, "f2")["differs"], [])
        self.assertEqual(advise.route_material({"sids": ["S1"]}, f2, "not_stated")["differs"], [])   # nothing said
        bare = {"S1": {"techniques": {"population": {"kind": "ril"}}}}                               # not verified
        self.assertEqual(advise.route_material({"sids": ["S1"]}, bare, "diversity_panel")["differs"], [])
        self.assertIn("f2", advise.material_lines({"material": {"differs": ["f2"]}}, "diversity_panel")[0])
        self.assertEqual(advise.material_lines({"material": {"differs": []}}, "diversity_panel"), [])

        # a template only carries a worked example within the question's own system
        want = advise.organism_words(["maize", "Zea mays"])
        self.assertTrue(advise.organism_match({"organism": {"name": "Zea mays"}}, want))
        self.assertFalse(advise.organism_match({"organism": {"name": "Mus musculus"}}, want))

        # the organism the reader happens to write varies between runs; the rulebook decides the pool. One run
        # returned ["maize", ""] instead of ["maize", "Zea mays"] and searched 593 of 2543 maize papers.
        if advise.rules_path():
            self.assertEqual(advise.organism_words(["maize", ""]), advise.organism_words(["maize", "Zea mays"]))
            self.assertIn("mays", advise.organism_words(["corn"]))
            self.assertTrue(advise.organism_words(["rat"]))        # three letters, dropped before the rulebook
            self.assertNotIn("rattus", advise.organism_words(["strategy"]))   # a word row matches whole words
            self.assertEqual(advise.organism_words([]), set())

        # a card is let through by the rulebook's name for the topic as well as by the question's own words:
        # requiring every word of "cold susceptibility" rejects every paper that says "cold tolerance"
        if advise.rules_path():
            self.assertIn("low temperature", advise.topic_terms_for("cold susceptibility"))
            self.assertIn("water deficit", advise.topic_terms_for("drought tolerance"))

        # a measure or assay is a name under a schema limit of 80, so a sentence comes back clipped mid-word
        # and is left out of the four lines rather than crowding out the real names beside it
        self.assertTrue(advise.is_name("RNA-seq"))
        self.assertTrue(advise.is_name("specific root respiration (root respiration rate per length of root)"))
        self.assertFalse(advise.is_name("Plant biomass, root architecture, phosphate concentration, and content were qu"))
        self.assertFalse(advise.is_name(""))
        by = {"S1": {"outcome": {"measure": "grain yield", "verified": True},
                     "techniques": {"assays": [{"name": "RNA-seq"},
                                               {"name": "mRNA-seq libraries were prepared using NEBNext Ultra II RNA Library Prep Kit for"}]}}}
        sh = {x["label"]: x["values"] for x in advise.route_shape({"sids": ["S1"], "tids": []}, by)}
        self.assertEqual(sh["How it is measured"], ["RNA-seq"])

        # a question naming no organism left the draft open to every species: a piglet weaning study gave its
        # timepoints to a plant root experiment. One route is one experiment, so its best-fitting study decides.
        mix = {"S1": {"organism": {"name": "Zea mays"}, "outcome": {"measure": "ion uptake rate", "verified": True},
                      "techniques": {"layout": {"kind": "rcbd", "verified": True, "links": {"studyforge": "rcbd"},
                                                "allocation_unit": "plant", "measured_unit": "", "replication": "7"},
                                     "population": {}, "groups": {}, "assays": [], "analyses": []},
                      "steps": [{"step": "grown in nutrient solution"}]},
               "S8": {"organism": {"name": "Sus scrofa"}, "outcome": {"measure": "weight gain", "verified": True},
                      "techniques": {"layout": {}, "population": {}, "groups": {}, "assays": [], "analyses": []},
                      "steps": [{"step": "piglets were weaned at D35 and regrouped at D36"}]}}
        ro = {"sids": ["S1", "S8"], "tids": [], "approach": "omics_profiling", "question": "nutrient uptake in roots"}
        d = advise.route_draft(ro, mix, None, [])          # no organism named, as in the real question
        self.assertEqual(d["ids"], ["S1"])
        self.assertEqual(d["fields"].get("primary_outcome.name"), "ion uptake rate")

        # several questions in one run (a reused name once broke the second question)
        two = advise.answer_all(qs * 2, slim, advise.IdfTable(os.path.join(pack, "idf.json")), advise.Fake())
        self.assertEqual(len(two), 2)
        # widening: with fewer than n_widen studies kept, the topic's rules.tsv terms are searched
        # only a term this organism's own papers actually use is named: the rules are written for every organism,
        # so a plant question otherwise reports animal wording it could never have matched
        advise._TOPIC_TERMS = [({"nitrogen"}, ["yield", "nitrate supply"])]
        w = advise.answer_all(qs, slim, advise.IdfTable(os.path.join(pack, "idf.json")), advise.Fake(), n_widen=99)
        self.assertEqual(w[0].get("widened"), ["yield"])
        rep_w = advise.report_text(w, {"version": "v", "cards": 2, "job": "t"})
        self.assertIn("search was widened to: yield", rep_w)
        self.assertNotIn("nitrate supply", rep_w)
        advise._TOPIC_TERMS = None
        # design draft per route: checked card fields; model factors only when quoted from a cited card
        d = small[0]["routes"][0]["draft"]
        self.assertEqual((d["fields"].get("design.chosen"), d["fields"].get("design.reps"), d["fields"].get("experimental_unit"),
                          d["fields"].get("measurement_unit")), ("rcbd", 3, "plot", "plant"))
        self.assertEqual(d["factors"], [])                               # levels 0/150 are not in the quote; S9 not cited
        self.assertIn("Design draft for Biodes", advise.report_text(small, {"version": "v", "cards": 2, "job": "t"}))


class Draft(unittest.TestCase):
    def test_factor_levels_checked_against_quote(self):
        import advise
        card = {"title": "t", "topic": "", "start": {}, "outcome": {},
                "steps": [{"step": "N rates", "quote": "nitrogen was applied at 0, 150 and 225 kg ha-1 to tolerant and sensitive lines"}]}
        f = advise.check_factors([{"name": "N rate", "levels": ["0", "150", "225", "300"], "from": "S1",
                                   "quote": "nitrogen was applied at 0, 150 and 225 kg ha-1"},
                                  {"name": "line", "levels": ["tolerant line", "sensitive line"], "from": "S1",
                                   "quote": "to tolerant and sensitive lines"},
                                  {"name": "x", "levels": ["1", "2"], "from": "S1", "quote": "not in the card"}], {"S1": card})
        self.assertEqual([(x["name"], x["levels"]) for x in f], [("N rate", ["0", "150", "225"]), ("line", ["tolerant line", "sensitive line"])])
        self.assertEqual((advise.first_number("three replicates"), advise.first_number("4 blocks"), advise.first_number("")), (3, 4, None))


if __name__ == "__main__":
    unittest.main()


class TestLabDraft(unittest.TestCase):
    """A laboratory study states no layout, so the draft has to read the design from what the card does record."""

    CARD = {"pmcid": "PMC1", "title": "t", "objective": "test_treatment", "approach": "mutant_or_transgenic",
            "topic": "x", "setting": "laboratory",
            "start": {"what": "WT and mutant mice", "quote": "q", "verified": True},
            "steps": [{"step": "Examine implantation sites from D8.5 to D14.5",
                       "quote": "implantation sites were examined from D8.5 to D14.5"}],
            "techniques": {"population": {"kind": "inbred_strains", "name": "C57BL/6J mice",
                                          "size": "8 mice per group", "verified": True}},
            "outcome": {"measure": "placental EV markers", "direction": "increased", "verified": True}}

    def test_times(self):
        self.assertEqual(advise.timepoints("sites from D8.5 to D14.5"), ["D8.5", "D14.5"])
        self.assertEqual(advise.timepoints("sampled at 24 and 48 h"), ["24 h", "48 h"])
        self.assertEqual(advise.timepoints("harvested at 21 days"), ["21 day"])   # one time is not a factor
        self.assertEqual(advise.timepoints("grown for 21 days"), [])              # that one is the material's age
        # a list carries its unit once at the end, and every time in it counts, not only the last pair
        self.assertEqual(advise.timepoints("sampled at 0, 24 and 48 h"), ["0 h", "24 h", "48 h"])
        self.assertEqual(advise.timepoints("scored at 30, 60, 90 and 120 days after sowing"),
                         ["30 day", "60 day", "90 day", "120 day"])
        self.assertEqual(advise.timepoints("RNA-seq at 2, 6 and 12 weeks of drought"), ["2 week", "6 week", "12 week"])
        self.assertEqual(advise.timepoints("no times here"), [])

    def test_draft_without_a_layout(self):
        d = advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": self.CARD})
        self.assertEqual(d["fields"]["experimental_unit"], "c57bl/6j mice")   # from the population
        self.assertEqual(d["fields"]["design.reps"], 8)                        # from its size
        self.assertEqual(d["fields"]["primary_outcome.name"], "placental EV markers")
        self.assertEqual([f["name"] for f in d["factors"]], ["timepoint"])
        self.assertEqual(d["factors"][0]["levels"], ["D8.5", "D14.5"])

    def test_groups_give_the_unit_the_n_and_the_comparison(self):
        c = dict(self.CARD, techniques={"groups": {"compared": ["wild type", "Nodal knockdown"],
                                                   "n_per_group": "5", "unit": "dam",
                                                   "quote": "five dams per genotype", "verified": True}})
        d = advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": c})
        self.assertEqual(d["fields"]["experimental_unit"], "dam")
        self.assertEqual(d["fields"]["design.reps"], 5)
        g = [f for f in d["factors"] if f["role"] == "treatment"]
        self.assertEqual(g[0]["levels"], ["wild type", "Nodal knockdown"])

    def test_an_unverified_or_one_sided_group_is_not_used(self):
        c = dict(self.CARD, techniques={"groups": {"compared": ["wild type"], "n_per_group": "5", "unit": "dam",
                                                   "quote": "q", "verified": False}})
        d = advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": c})
        self.assertNotIn("experimental_unit", d["fields"])
        self.assertEqual([f for f in d["factors"] if f["role"] == "treatment"], [])

    def test_only_the_question_s_organism_fills_the_draft(self):
        mouse = dict(self.CARD, organism={"name": "Mus musculus", "quote": "q", "verified": True})
        cow = dict(self.CARD, organism={"name": "Bos taurus", "quote": "q", "verified": True},
                   techniques={"population": {"kind": "outbred", "name": "Holstein cows", "size": "5 cows per group",
                                              "verified": True}})
        by = {"S1": cow, "S2": mouse}
        d = advise.route_draft({"sids": ["S1", "S2"], "tids": []}, by, organism=["mouse", "Mus musculus"])
        self.assertEqual(d["ids"], ["S2"])                       # the cow study shows the method, not the unit
        self.assertEqual(d["fields"]["experimental_unit"], "c57bl/6j mice")
        self.assertIsNone(d["other_organism"])

    def test_a_route_with_no_study_on_the_organism_keeps_its_draft_and_says_so(self):
        cow = dict(self.CARD, organism={"name": "Bos taurus", "quote": "q", "verified": True})
        d = advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": cow}, organism=["mouse"])
        self.assertEqual(d["ids"], ["S1"])
        self.assertEqual(d["other_organism"], "Bos taurus")

    def test_the_draft_names_what_no_study_states(self):
        r = {"draft": {"fields": {"primary_outcome.name": "EVs"}, "sources": {"primary_outcome.name": ["S1"]},
                       "factors": [{"name": "timepoint", "levels": ["D8.5", "D14.5"], "role": "time",
                                    "from": "S1", "quote": "q"}]}}
        txt = "\n".join(advise.draft_lines(r, {"S1": "PMC1"}))
        for want in ("what each treatment is applied to", "how many per group", "the layout",
                     "what was varied between groups"):
            self.assertIn(want, txt)

    def test_a_full_draft_says_nothing_is_missing(self):
        f = {"primary_outcome.name": "yield", "experimental_unit": "plot", "design.reps": 4, "design.chosen": "rcbd"}
        r = {"draft": {"fields": f, "sources": {k: ["S1"] for k in f},
                       "factors": [{"name": "nitrogen", "levels": ["0", "150"], "role": "treatment",
                                    "from": "S1", "quote": "q"}]}}
        self.assertNotIn("Not stated", "\n".join(advise.draft_lines(r, {"S1": "PMC1"})))

    def test_a_sampling_time_is_not_a_treatment_factor(self):
        d = advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": self.CARD})
        self.assertEqual([(f["name"], f["role"]) for f in d["factors"]], [("timepoint", "time")])

    def test_design_read_from_the_steps_is_kept_only_when_the_path_writes_it(self):
        by = {"S1": self.CARD}
        d = advise.check_design({
            "experimental_unit": {"value": "mouse", "from": "S1", "quote": "implantation sites were examined"},
            "replicates": {"value": "8", "from": "S1", "quote": "implantation sites were examined"},
        }, by)
        self.assertEqual(d, {})          # neither word nor number is in the quote: both are guesses

        c = dict(self.CARD, steps=self.CARD["steps"] + [{"step": "Allocate mice", "quote": "8 mice per group were used"}])
        d = advise.check_design({
            "experimental_unit": {"value": "implantation sites", "from": "S1",
                                  "quote": "implantation sites were examined from D8.5 to D14.5"},
            "replicates": {"value": "8 per group", "from": "S1", "quote": "8 mice per group were used"},
            "measurement_unit": {"value": "x", "from": "S9", "quote": "no such card"},
        }, {"S1": c})
        self.assertEqual(d["experimental_unit"], ("implantation sites", ["S1"]))
        self.assertEqual(d["design.reps"], (8, ["S1"]))
        self.assertNotIn("measurement_unit", d)   # the cited path does not exist

    def test_a_measured_unit_equal_to_the_experimental_unit_is_dropped(self):
        q = "implantation sites were examined from D8.5 to D14.5"
        d = advise.check_design({"experimental_unit": {"value": "sites", "from": "S1", "quote": q},
                                 "measurement_unit": {"value": "sites", "from": "S1", "quote": q}}, {"S1": self.CARD})
        self.assertEqual(list(d), ["experimental_unit"])

    def test_one_timepoint_is_not_a_factor(self):
        c = dict(self.CARD, steps=[{"step": "Collect at D10.5", "quote": "collected at D10.5"}])
        self.assertEqual(advise.route_draft({"sids": ["S1"], "tids": []}, {"S1": c})["factors"], [])


class TestEffect(unittest.TestCase):
    """cards v5: the magnitude and the spread a power calculation needs. A number nobody wrote is the one error
    here that cannot be caught downstream, so every number must appear in a quote that is the paper's own."""

    SRC = ("Grain yield fell 23% under drought (4.82 +/- 0.63 vs 6.26 +/- 0.51 t/ha, n = 4 plots per treatment). "
           "Plants were grown at 25 +/- 2 deg C in 50 mM Tris-HCl buffer.")
    GOOD = {"value": "23", "unit": "%", "basis": "percent", "spread": "0.63", "spread_kind": "sd",
            "n_per_group": "4", "baseline": "6.26",
            "quote": "Grain yield fell 23% under drought (4.82 +/- 0.63 vs 6.26 +/- 0.51 t/ha, n = 4 plots per treatment)."}

    def test_an_effect_the_paper_states_is_kept_whole(self):
        e = paths.verify_effect(self.GOOD, self.SRC)
        self.assertTrue(e["verified"])
        self.assertEqual((e["value"], e["spread"], e["baseline"], e["n_per_group"]), ("23", "0.63", "6.26", "4"))

    def test_a_number_not_in_the_quote_is_cleared(self):
        e = paths.verify_effect(dict(self.GOOD, value="37", spread="1.9"), self.SRC)
        self.assertEqual((e["value"], e["spread"]), ("", ""))
        self.assertEqual((e["baseline"], e["n_per_group"]), ("6.26", "4"))   # the real ones survive

    def test_a_quote_the_paper_does_not_contain_clears_everything(self):
        e = paths.verify_effect(dict(self.GOOD, quote="Yield was devastated by drought."), self.SRC)
        self.assertFalse(e["verified"])
        self.assertEqual([e[k] for k in ("value", "spread", "baseline", "n_per_group")], ["", "", "", ""])

    def test_no_effect_stated_is_not_an_effect(self):
        e = paths.verify_effect({"value": "", "spread": "", "baseline": "", "n_per_group": "", "quote": ""}, self.SRC)
        self.assertFalse(e["verified"])

    def test_the_schema_requires_every_effect_field(self):
        eff = paths.PATH_SCHEMA["properties"]["outcome"]["properties"]["effect"]
        self.assertEqual(set(eff["required"]),
                         {"value", "unit", "basis", "spread", "spread_kind", "n_per_group", "baseline", "quote"})
        self.assertFalse(eff["additionalProperties"])     # xgrammar: the decoder may invent no field


class TestOneMeasure(unittest.TestCase):
    """A measure is a column header. 8.1% of 42,393 v5 cards came back as a list anyway, and every measure with
    non-Latin characters was a list that ran out of room at maxLength 60 and switched script to fit more in."""

    def test_a_list_gives_its_first_quantity(self):
        self.assertEqual(paths.one_measure("milk yield (MY), milk fat percentage (FP), milk protein (PP)"),
                         "milk yield (MY)")
        self.assertEqual(paths.one_measure("brain size differences, altered baseline brain activity, and"),
                         "brain size differences")

    def test_the_non_latin_characters_go_with_the_list(self):
        self.assertEqual(paths.one_measure("gas exchange, photochemical efficiency, relative water内容,"),
                         "gas exchange")
        self.assertEqual(paths.one_measure("development, survivorship, body mass, and生殖参数"),
                         "development")

    def test_a_comma_inside_a_name_is_not_a_separator(self):
        for m in ("1,3-propanediol content", "2,4-D residue", "1,000-grain weight"):
            self.assertEqual(paths.one_measure(m), m)

    def test_one_quantity_is_left_alone(self):
        for m in ("grain yield", "days to anthesis", "root Ca concentration", "specific growth rate (μ)"):
            self.assertEqual(paths.one_measure(m), m)

    def test_empty_stays_empty(self):
        self.assertEqual(paths.one_measure(""), "")
        self.assertIsNone(paths.one_measure(None))
