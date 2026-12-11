#!/usr/bin/env python3
"""Which of Simitall's power-moving settings the papers already state, so the advisor can offer them.

    python3 advisor/mine_parameters.py --cards $BASE/advisor_pack/cards.jsonl.gz --show 12

Simitall d5d096c flags 41 parameters as moving a power answer and gives each a question and an answer_field
(study_spec.json simulation.parameters.<simulator>.<argument>). Every unanswered one is a default the power
number silently rests on.

Some of those the researcher alone can answer -- the difference that matters to them. Others are properties of
a trait in an organism that the literature really does report, and heritability is the clearest: it moves power
a lot, it transfers between studies, and unlike a residual SD it is routinely in the abstract.

This counts how often each is stated as text in the cards. The residual-SD count (mine_effect_sizes.py) came
back under 1% because method sentences hold reagent concentrations, not results. Heritability may be different
because it is a headline number. Measure before building, as with the effect sizes.

Reports only; writes nothing.
"""
import argparse, collections, glob, gzip, json, re, sys

N = r"\d*\.?\d+"
PATTERNS = {
    # the number is 0-1, or a percentage; both forms are common
    "heritability": re.compile(
        rf"\b(?:broad|narrow)[- ]sense heritabilit\w*|heritabilit\w*\s*(?:\(\s*[hH]\s*2?\s*\))?\s*"
        rf"(?:of|was|were|=|:|ranged?(?:\s+from)?)?\s*{N}|\b[hH]\s*2\s*(?:=|of|was|:)\s*{N}", re.I),
    "h2 with a value":  re.compile(rf"\b[hH]\s*[²2]\s*(?:=|of|was|:)\s*({N})"),
    "sequencing depth": re.compile(rf"{N}\s*(?:million|M|G)?\s*(?:paired[- ]end\s*)?reads|depth of\s*{N}\s*(?:x|-fold|million)", re.I),
    "read length":      re.compile(rf"{N}\s*[- ]?bp\s*(?:paired|single)[- ]end|PE\s*{N}\b", re.I),
    "genes tested":     re.compile(rf"{N}[,\d]*\s*(?:genes|transcripts|loci|markers|SNPs)\b", re.I),
    "guides per gene":  re.compile(rf"{N}\s*(?:sgRNAs?|guides?)\s*per\s*gene", re.I),
    "fdr threshold":    re.compile(r"\b(?:FDR|q[- ]value|adjusted p)\s*[<=]\s*0?\.\d+", re.I),
}
VALUE = re.compile(rf"\b[hH]\s*[²2]?\s*(?:=|of|was|:)\s*({N})")


def text_of(c):
    o = c.get("outcome") or {}
    parts = [o.get("what", ""), o.get("quote", ""), (o.get("effect") or {}).get("quote", "")]
    parts += [s.get("quote", "") for s in (c.get("steps") or [])]
    t = c.get("techniques") or {}
    for k in ("layout", "groups", "population"):
        parts.append((t.get(k) or {}).get("quote", ""))
    parts += [x.get("quote", "") for x in (t.get("assays") or []) + (t.get("analyses") or [])]
    return " ".join(p for p in parts if p)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cards", nargs="+", required=True)
    ap.add_argument("--show", type=int, default=10)
    a = ap.parse_args()

    files = [f for p in a.cards for f in sorted(glob.glob(p))] or a.cards
    hits = collections.Counter()
    examples = collections.defaultdict(list)
    h2_values = []
    total = 0
    for fn in files:
        op = gzip.open if fn.endswith(".gz") else open
        with op(fn, "rt", encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                try:
                    c = json.loads(line)
                except json.JSONDecodeError:
                    continue
                total += 1
                txt = text_of(c)
                for name, rx in PATTERNS.items():
                    m = rx.search(txt)
                    if m:
                        hits[name] += 1
                        if len(examples[name]) < a.show:
                            s = max(0, m.start() - 40)
                            examples[name].append(" ".join(txt[s:m.end() + 40].split()))
                for m in VALUE.finditer(txt):
                    try:
                        v = float(m.group(1))
                    except ValueError:
                        continue
                    if 0 < v <= 1:          # a heritability, not a chi-square or a year
                        h2_values.append(v)

    if not total:
        sys.exit("no cards read: check --cards")
    print(f"cards read: {total}\n")
    for name in PATTERNS:
        print(f"  {name:18} {hits[name]:6d}  {100.0 * hits[name] / total:5.1f}%")
    if h2_values:
        h2_values.sort()
        q = lambda p: h2_values[int(p * (len(h2_values) - 1))]
        print(f"\n  heritability values parsed: {len(h2_values)}"
              f"   median {q(0.5):.2f}   quartiles {q(0.25):.2f}-{q(0.75):.2f}"
              f"   (Simitall's default is 0.5)")
    for name in PATTERNS:
        if examples[name]:
            print(f"\n--- {name} ---")
            for e in examples[name]:
                print("   ", e[:150])


if __name__ == "__main__":
    main()
