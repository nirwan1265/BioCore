"""Offline tests: a tiny made-up corpus, the index, retrieval, and the answer checks with the fake backend."""
import gzip, json, os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
import advise, answer, retrieve  # noqa: E402

TEXTS = {
    "PMC1": "Maize inbred lines B73 and Mo17 were grown in the field under low and high nitrogen. The experiment was a "
            "split-plot design with nitrogen on main plots and genotypes on subplots in four blocks. Grain yield was measured.",
    "PMC2": "Rice seedlings were grown in a growth chamber under salt stress. Root length was measured after two weeks.",
    "PMC3": "A maize nested association mapping population was evaluated under nitrogen deficiency in two locations. "
            "Plant height and leaf chlorophyll were scored on 5000 lines.",
    "PMC4": "Mice were fed a high fat diet for eight weeks. Body weight was recorded weekly.",
}


class T(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.d = tempfile.mkdtemp()
        man, cand = os.path.join(cls.d, "manifest.jsonl"), os.path.join(cls.d, "cand.jsonl.gz")
        with open(man, "w") as m, gzip.open(cand, "wt") as c:
            for pid, text in TEXTS.items():
                p = os.path.join(cls.d, pid + ".txt"); open(p, "w").write(text)
                m.write(json.dumps({"pmcid": pid, "path": p, "title": f"title {pid}", "year": "2020"}) + "\n")
                c.write(json.dumps({"pmcid": pid, "title": f"title {pid}", "organism": "", "comparison": ""}) + "\n")
        cls.idx = os.path.join(cls.d, "index")
        subprocess.run([sys.executable, os.path.join(ROOT, "retrieve.py"), "build", "--manifest", man, "--candidates", cand,
                        "--out", cls.idx], check=True, capture_output=True)

    def test_retrieval_ranks_the_maize_nitrogen_papers_first(self):
        hits = retrieve.retrieve(retrieve.Index(self.idx), "maize under nitrogen", 3)
        self.assertEqual({h["paper"]["pmcid"] for h in hits[:2]}, {"PMC1", "PMC3"})
        self.assertNotIn("PMC4", [h["paper"]["pmcid"] for h in hits])

    def test_a_paper_must_use_the_specific_terms(self):
        ix = retrieve.Index(self.idx)
        # 'measured' is in three of four papers (low idf), 'chlorophyll' in one: only chlorophyll is required
        req = {t for t, j in ix.vocab.items() if j in set(ix.required("chlorophyll measured"))}
        self.assertEqual(req, {"chlorophyll"})
        self.assertEqual([h["paper"]["pmcid"] for h in retrieve.retrieve(ix, "chlorophyll measured", 3)], ["PMC3"])

    def test_must_phrases_and_stemming(self):
        ix = retrieve.Index(self.idx)
        hits = retrieve.retrieve(ix, "how do lines compare", 4, must=[("maize Zea mays", "any"), ("nitrogen", "top")])
        self.assertEqual({h["paper"]["pmcid"] for h in hits}, {"PMC1", "PMC3"})
        self.assertEqual(retrieve.stem("compared"), retrieve.stem("compare"))
        self.assertEqual(retrieve.stem("lines"), "line")

    def test_index_is_never_overwritten(self):
        r = subprocess.run([sys.executable, os.path.join(ROOT, "retrieve.py"), "build", "--manifest", "x", "--candidates", "y",
                            "--out", self.idx], capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)

    def test_checks(self):
        ps = {"P1": TEXTS["PMC1"]}
        ans = {"published": [{"kind": "material", "what": "B73 and Mo17", "quote": "Maize inbred lines B73 and Mo17", "passage": "P1"},
                             {"kind": "layout", "what": "invented", "quote": "a randomized lattice with 9 reps", "passage": "P1"},
                             {"kind": "layout", "what": "wrong id", "quote": "four blocks", "passage": "P7"}],
               "options": [{"design": "NAM under low N", "why": "maps NUE", "basis": "published", "passages": []},
                           {"design": "add line PHZ51 as a check", "why": "x", "basis": "suggestion", "passages": []}],
               "decide": ["how many N levels"]}
        c = answer.check(ans, ps, "maize nitrogen")
        self.assertEqual(len(c["published"]), 1)
        self.assertEqual(len(c["dropped"]), 2)
        self.assertEqual(c["options"][0]["basis"], "suggestion")
        self.assertIn("PHZ51", c["unfound_names"])
        self.assertNotIn("B73", c["unfound_names"])
        # the judge: an unsupported fact is dropped, an option whose cited study used it for something else is a suggestion
        c2 = answer.apply_judgements(answer.check(ans, ps, "maize nitrogen"), [{"supports": False, "on_question": True}],
                                     [])
        self.assertEqual(c2["published"], [])
        c3 = answer.check(dict(ans, options=[{"design": "split plot", "why": "x", "basis": "published", "passages": ["P1"]}]), ps, "q")
        c3 = answer.apply_judgements(c3, [{"supports": True}], [{"used_there": False, "fits_question": True}])
        self.assertEqual(c3["options"][0]["basis"], "suggestion")
        # a suggestion whose parts contradict it is dropped
        c5 = answer.check(dict(ans, options=[{"design": "N rates", "material": "", "treatments": "salt", "layout": "", "replication": "",
                                               "why": "x", "basis": "suggestion", "passages": []}]), ps, "q")
        c5 = answer.apply_judgements(c5, [], [], [{"fits_question": True, "parts_consistent": False}])
        self.assertEqual(c5["options"], [])
        self.assertEqual(len(c5["dropped_options"]), 1)

    def test_verified_quote(self):
        ps = {"P1": TEXTS["PMC1"]}
        t = "Seeds were surface sterilized with 10% H 2 O 2 solution for 30 min and germinated on filter paper in the dark."
        self.assertEqual(answer.verified_quote("sterilized with 10% H2O2 solution for 30 min", t), "sterilized with 10% H2O2 solution for 30 min")
        cut = answer.verified_quote("germinated on filter paper in the dark at 28 degrees C and then", t)
        self.assertIsNone(cut)   # the matching opening is under 85% of the quote
        cut = answer.verified_quote("Seeds were surface sterilized with 10% H 2 O 2 solution for 30 min and germinated用于", t)
        self.assertTrue(cut.endswith("…") and "用" not in cut)
        self.assertIsNone(answer.verified_quote("not stated", t))
        # a quote taken from the title shown with the passage is accepted
        c4 = answer.check({"published": [{"kind": "setting", "what": "t", "quote": "nitrogen trial in maize", "passage": "P1"}]}, ps, "q", {"P1": "A nitrogen trial in maize"})
        self.assertEqual(len(c4["published"]), 1)

    def test_titles_with_markup_and_passage_numbers(self):
        c = answer.check({"published": [{"kind": "setting", "what": "t", "quote": "in maize (Zea mays L.) lines", "passage": "P1"}],
                          "options": [{"design": "as in P1, use B73", "why": "x", "basis": "suggestion", "passages": []}]},
                         {"P1": TEXTS["PMC1"]}, "q", {"P1": "N in maize (<i>Zea mays</i> L.) lines"})
        self.assertEqual(len(c["published"]), 1)
        self.assertNotIn("P1", c["unfound_names"])
        self.assertEqual(answer.unnumber("as in P1 and P2", {"P1": "PMC1"}), "as in PMC1 and P2")

    def test_fake_run_writes_report(self):
        q = os.path.join(self.d, "q.txt"); open(q, "w").write("# comment\nmaize nitrogen field experiment\n")
        subprocess.run([sys.executable, os.path.join(ROOT, "answer.py"), "--index", self.idx, "--questions", q,
                        "--out-root", self.d, "--job-id", "t", "--backend", "fake"], check=True, capture_output=True)
        out = os.path.join(self.d, "advisor_q_t")
        s = json.load(open(os.path.join(out, "summary.json")))
        self.assertEqual((s["n_questions"], s["published_kept"], s["published_dropped_quote"], s["options_published"]), (1, 1, 1, 0))
        self.assertEqual(s["papers_direct"], s["papers_judged"])
        rep = open(os.path.join(out, "report.md")).read()
        self.assertIn("BioCore's suggestion", rep)
        self.assertIn("XZ123", rep)   # flagged in the checks


if __name__ == "__main__":
    unittest.main()


def test_route_sim_reads_the_simulators_a_route_asks_for():
    """The cards name the assays, the analyses and the material; techniques.tsv maps them onto the words
    simitall's simulators.tsv matches on. Nothing was passed before, so every genetics and assay route stayed
    off and a question about genes was simulated as one continuous trait."""
    by = {
        "S1": {"techniques": {
            # no "verified" key: verify_techniques drops an assay whose quote failed, so one that is here is
            # verified. Only population carries the flag, because it is kept and marked rather than dropped.
            "assays": [{"kind": "rnaseq"}, {"kind": "genotyping"},
                       {"kind": "imaging"}],                        # phenotyping: no simulator of its own
            "analyses": [{"kind": "association"}],
            "population": {"kind": "ril", "verified": True}}},
        "S2": {"techniques": {
            "assays": [{"kind": "rnaseq"}],
            "analyses": [], "population": {"kind": "ril", "verified": True}}},
    }
    out, src = advise.route_sim(["S1", "S2"], by)
    assert out["assays"] == ["gbs", "gwas", "rnaseq"]
    assert out["population.mating"] == "ril"
    assert src["population.mating"] == ["S1", "S2"]
    assert "imaging" not in str(out["assays"])   # mapped to no simulator, so nothing is asked for


def test_route_sim_asks_for_no_simulator_but_still_records_the_goal():
    """Plain phenotyping needs no simulator of its own -- it is the outcome layer. The goal is separate: it is
    what Simitall plants as truth and what Bioana fits, and the card records it either way."""
    by = {"S1": {"techniques": {"assays": [{"kind": "trait_measurement"}],
                                "analyses": [{"kind": "treatment_effect"}],
                                "population": {"kind": "not_applicable", "verified": True}}}}
    out, src = advise.route_sim(["S1"], by)
    assert "assays" not in out and "population.mating" not in out
    assert out["analysis.primary_goal"] == "treatment_effect"


def test_route_sim_is_silent_when_the_cards_record_nothing_mappable():
    by = {"S1": {"techniques": {"assays": [{"kind": "microscopy"}],
                                "analyses": [{"kind": "enrichment"}],   # maps to no goal
                                "population": {"kind": "not_applicable", "verified": True}}}}
    out, src = advise.route_sim(["S1"], by)
    assert out == {} and src == {}


def test_the_goal_a_routes_studies_most_often_record_leads():
    by = {"S1": {"techniques": {"assays": [], "analyses": [{"kind": "association"}], "population": {}}},
          "S2": {"techniques": {"assays": [], "analyses": [{"kind": "association"},
                                                           {"kind": "treatment_effect"}], "population": {}}}}
    out, src = advise.route_sim(["S1", "S2"], by)
    assert out["analysis.goals"] == ["association", "treatment_effect"]
    assert out["analysis.primary_goal"] == "association"
    assert src["analysis.primary_goal"] == ["S1", "S2"]


def test_pop_size_reads_the_population_not_the_parents():
    assert advise.pop_size("200 RILs") == 200
    assert advise.pop_size("derived from 2 parents, 180 RILs") == 180
    assert advise.pop_size("a panel of 1,560 accessions") == 1560
    assert advise.pop_size("a RIL population") is None          # no size recorded, no factor
    assert advise.pop_size("") is None


def test_genotype_factor_named_so_simitall_recognises_it():
    """simitall's genetics.json matches a genotype factor by name alone; without one every genetics route it
    matched is reported needs_genotype_factor and no genotypes are simulated."""
    pop = [("S1", {"kind": "ril", "size": "200 RILs", "quote": "a population of 200 RILs", "verified": True})]
    f = advise.genotype_factor(pop, {})
    assert len(f) == 1
    assert f[0]["name"] == "line" and f[0]["n_levels"] == 200 and f[0]["from"] == "S1"
    assert "levels" not in f[0]        # Biodes names them itself (layout_from_spec); none are invented here


def test_genotype_factor_not_made_from_a_group_size():
    """A mouse inbred_strains card records "8 mice per group" in size: a group size, not a count of strains."""
    pop = [("S1", {"kind": "inbred_strains", "size": "8 mice per group", "quote": "q", "verified": True})]
    assert advise.genotype_factor(pop, {}) == []
    pop = [("S1", {"kind": "ril", "size": "a RIL population", "quote": "q", "verified": True})]
    assert advise.genotype_factor(pop, {}) == []     # no size recorded


def test_draft_carries_the_organism_for_simitalls_genome_table():
    """simitall keys chromosome count and cM map on spec$organism (inst/suite/organisms.tsv). A spec that reaches
    it without one falls back to a generic 5-chromosome, 100 kb genome and says so."""
    by = {"S1": {"organism": {"name": "Eragrostis tef", "verified": True},
                 "outcome": {"measure": "grain yield", "verified": True},
                 "techniques": {"layout": {}, "groups": {}, "population": {}}}}
    route = {"sids": ["S1"], "tids": []}
    dr = advise.route_draft(route, by, organism=["tef"])
    assert dr["fields"]["organism"] == "tef"          # the question's own word wins

    # question named none: the study that decides the organism names it too
    dr = advise.route_draft(route, by, organism=[])
    assert dr["fields"]["organism"] == "Eragrostis tef"
    assert dr["sources"]["organism"] == ["S1"]


def test_draft_leaves_out_an_organism_no_card_and_no_question_names():
    by = {"S1": {"organism": {}, "outcome": {"measure": "grain yield", "verified": True},
                 "techniques": {"layout": {}, "groups": {}, "population": {}}}}
    dr = advise.route_draft({"sids": ["S1"], "tids": []}, by, organism=[])
    assert "organism" not in dr["fields"]
