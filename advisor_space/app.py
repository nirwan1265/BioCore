# BioCore literature advisor, trial version (Gemini). The study records, word weights, trait ontologies and the
# advisor code are one versioned Hugging Face dataset (ADVISOR_DATA, optional ADVISOR_REVISION), made by
# BioDesignGPT advisor/export_cards.py. The user's Gemini key is used for their request only and never stored.
import gzip, json, os, sys

import gradio as gr
from huggingface_hub import snapshot_download

# ZeroGPU hardware requires one @spaces.GPU function at startup; the advisor needs no GPU (Gemini does the
# thinking), so this one is never called and the app runs on the Space's CPU.
try:
    import spaces

    @spaces.GPU
    def _zerogpu_check():
        return None
except ImportError:          # CPU hardware or a local run
    pass

DATA = os.environ.get("ADVISOR_DATA", "nirwan1265/biodes-advisor-cards")
ROOT = snapshot_download(DATA, repo_type="dataset", revision=os.environ.get("ADVISOR_REVISION") or None,
                         token=os.environ.get("HF_TOKEN") or None)
sys.path.insert(0, os.path.join(ROOT, "code"))
import advise, gemini, paths, retrieve, traits  # noqa: E402

MAN = json.load(open(os.path.join(ROOT, "manifest.json")))
CARDS = [json.loads(l) for l in gzip.open(os.path.join(ROOT, "cards.jsonl.gz"), "rt", encoding="utf-8")]
for c in CARDS:
    c["_toks"] = retrieve.tokens(advise.card_text(c))
    t = c.get("techniques") or {}
    for field, key in (("layout", "layout"), ("population", "population")):
        if t.get(key) and t[key].get("verified"):
            t[key]["links"] = paths.LINKS.get((field, t[key].get("kind")), {})
    for field, key in (("assay", "assays"), ("analysis", "analyses")):
        for x in t.get(key) or []:
            x["links"] = paths.LINKS.get((field, x.get("kind")), {})
IDF = advise.IdfTable(os.path.join(ROOT, "idf.json"))
OBO = [os.path.join(ROOT, "ontologies", f) for f in sorted(os.listdir(os.path.join(ROOT, "ontologies")))] \
    if os.path.isdir(os.path.join(ROOT, "ontologies")) else []
advise.TRAITS = traits.Traits(OBO) if OBO else None
CONTACT = os.environ.get("ADVISOR_CONTACT", "tandukar.nirwan@gmail.com")

NOTICE = (
    "> **Trial advisor (smaller model).** These answers are written by Google Gemini from study records of "
    f"{MAN['cards']:,} open-access papers. Gemini is a smaller, shared model, so be **specific and clear**: name the "
    "organism, what you want to find, test or develop, and the trait, treatment or gene (e.g. *maize: which nitrogen "
    "rates keep grain yield, and how were the trials laid out?*). Every study, quote and number below is checked "
    "against the records, but the judging and the plans are better with the **full advisor (Qwen2.5-72B, same "
    f"papers)**: contact the author ({CONTACT}) to use it.\n")


def route_summary(r, ro):
    """A route for BioCore: its plan steps and the design draft Biodes starts from (values with their papers)."""
    ids = {**{k["sid"]: k["card"]["pmcid"] for k in r["kept"]}, **{t: c["pmcid"] for t, c in r.get("template_ids", {}).items()}}
    dr = ro.get("draft") or {}
    cite = lambda xs: ", ".join(f"{x} {ids.get(x, '')}".strip() for x in xs)
    return {"approach": ro["approach"], "based_on": cite(ro["sids"] or ro["tids"]), "templates_only": not ro["sids"],
            "steps": [s["step"] for s in ro["plan"]["steps"]],
            # which parts of the question this route works on, and which it misses that another route covers
            "aspects": ro.get("aspects") or [], "misses": ro.get("misses") or [],
            # how much of the design the papers recorded: thin says most of it would be Biodes's defaults
            "evidence": ro.get("evidence") or {},
            # the four things a design settles, each from the route's own cards, so two routes can be told apart
            "shape": [{"label": x["label"], "values": x["values"], "source": cite(x["from"])} for x in ro.get("shape") or []],
            "draft": {"fields": dr.get("fields", {}), "sources": {k: cite(v) for k, v in dr.get("sources", {}).items()},
                      "other_organism": dr.get("other_organism"),
                      # role says what the factor is: a treatment to compare, or the times the study sampled at
                      "factors": [{"name": f["name"], "levels": f["levels"], "role": f.get("role", "treatment"),
                                   "source": cite([f["from"]]), "quote": f["quote"]}
                                  for f in dr.get("factors", [])]}}


def ask(question, gemini_key):
    question = (question or "").strip()
    if not question:
        return NOTICE + "\nType a research question.", {}
    own = (gemini_key or "").strip()
    key = own or os.environ.get("GEMINI_API_KEY", "")      # the visitor's key, else the Space owner's shared key
    if not key:
        return NOTICE + "\nThis trial needs a Gemini API key (free at aistudio.google.com).", {"need_key": True}
    be = gemini.Gemini(key=key, cache=os.path.join("/tmp", "gemini_cache"))
    try:
        rows = advise.answer_all([question], CARDS, IDF, be)
    except SystemExit as e:                 # Google refused (bad key, quota, overload)
        msg = str(e)
        if not own and ("quota" in msg or "API key" in msg or "API_KEY" in msg):
            return (NOTICE + "\n**The shared Gemini key has no free requests left right now.** Paste your own Gemini "
                    "API key (free at aistudio.google.com) to continue.", {"need_key": True, "error": msg})
        return NOTICE + f"\n**Gemini did not answer:** {msg}", {"error": msg}
    text = advise.report_text(rows, {"version": advise.VERSION, "cards": len(CARDS), "job": "trial",
                                     "model": be.model})
    body = text.split("\n", 2)[2] if text.startswith("# ") else text      # the run header is for cluster reports
    r = rows[0]
    summary = {"question": question, "read": r["read"], "studies": [k["card"]["pmcid"] for k in r["kept"]],
               "templates": [c["pmcid"] for c in r.get("templates", [])],
               "routes": [dict(route_summary(r, ro), markdown=advise.route_markdown(r, ro, n)) for n, ro in enumerate(r.get("routes", []))],
               # the routes as stages of one study when they chain, empty when they are alternatives to pick between
               "programme": r.get("programme") or [],
               "programme_markdown": "\n".join(advise.programme_lines(r)),
               # what the question was read as (and any widening): everything before the studies
               "overview": body.split("### What published studies did")[0].split("### For your case")[0].strip(),
               "values": r.get("values", []), "model": be.usage(), "advisor": advise.VERSION, "data": MAN.get("advisor_version")}
    return NOTICE + "\n" + body, summary


with gr.Blocks(title="BioCore literature advisor (trial)") as demo:
    gr.Markdown("# BioCore literature advisor (trial)\nWhat published studies did for your question, and plans built from them.")
    q = gr.Textbox(label="Research question", lines=3)
    k = gr.Textbox(label="Your Gemini API key (optional: a shared key is used until its free requests run out)", type="password")
    go = gr.Button("Ask", variant="primary")
    out = gr.Markdown()
    js = gr.JSON(label="Summary")
    go.click(ask, [q, k], [out, js], api_name="advise")

demo.queue(default_concurrency_limit=2).launch()
