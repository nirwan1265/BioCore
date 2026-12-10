#!/usr/bin/env python3
"""How often the cards already carry the numbers a power calculation needs.

    python3 advisor/mine_effect_sizes.py --cards $BASE/advisor_pack/cards.jsonl.gz [--show 15]

Biodes reaches Simitall with power.minimum_detectable_difference and power.residual_sd unset, so every
simulated outcome uses a default intercept and a default spread: the design is right and the numbers mean
nothing. Those two values are what the whole project is for -- a replicate count that follows from an effect
size and a variability rather than from what one paper happened to do.

The card schema has no field for either (outcome is measure / direction / what / quote, and direction is
"increased" with no magnitude), so no card records them as data. The question this script answers is whether
they are nonetheless present as text in the quotes that were kept, which decides what to do next:

  mostly present  -> parse them out of the existing cards; no GPU, no re-card.
  mostly absent   -> the reader never saw them or never kept them, so parsing cannot help and the choice is a
                     re-card with an effect field, or Biodes asking the researcher outright.

Nothing is written. The output is counts, per pattern, with examples to read.
"""
import argparse, collections, glob, gzip, json, re, sys

N = r"\d+(?:[.,]\d+)?"
# Each pattern is one way a paper states a magnitude or a spread. They are deliberately plain: this is a count
# of what is there to parse, not a parser, and a pattern that needs tuning would flatter the answer.
PATTERNS = {
    "mean +/- spread":  re.compile(rf"{N}\s*(?:±|\+/-|\+-)\s*{N}"),
    "percent change":   re.compile(rf"(?:by|of|to|was|were|a)\s+{N}\s*%|{N}\s*%\s*(?:lower|higher|increase|decrease|reduction|greater|less)"),
    "fold change":      re.compile(rf"{N}[-\s]*fold"),
    "named sd or se":   re.compile(rf"\b(?:SD|S\.D\.|SE|S\.E\.|SEM|standard deviation|standard error|CV)\b\s*(?:of|=|:|was)?\s*{N}", re.I),
    "n per group":      re.compile(rf"\bn\s*[=of]{{1,2}}\s*{N}", re.I),
    "p value":          re.compile(r"\bp\s*[<=>]\s*0?\.\d+", re.I),
    "difference+unit":  re.compile(rf"(?:by|of)\s+{N}\s*(?:g|kg|mg|cm|mm|m|t/ha|kg/ha|%|days?|°C|mmol|umol|μmol|mM|uM)\b"),
}


def card_text(c):
    """Every place a card keeps a sentence from the paper. A magnitude is as likely in a step as in the
    outcome: "plants were 12.3 +/- 2.1 cm" is a method sentence."""
    o = c.get("outcome") or {}
    parts = [o.get("what", ""), o.get("quote", "")]
    parts += [s.get("quote", "") for s in (c.get("steps") or [])]
    t = (c.get("techniques") or {})
    parts += [(t.get("groups") or {}).get("quote", ""), (t.get("groups") or {}).get("n_per_group", "")]
    parts += [(t.get("layout") or {}).get("quote", ""), (t.get("layout") or {}).get("replication", "")]
    return " ".join(p for p in parts if p)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cards", nargs="+", required=True,
                    help="cards.jsonl.gz from advisor_pack, or paths_*.jsonl (globs expanded here too)")
    ap.add_argument("--show", type=int, default=10, help="examples to print per pattern")
    ap.add_argument("--outcome-only", action="store_true", help="look only at outcome.what and outcome.quote")
    a = ap.parse_args()

    files = [f for p in a.cards for f in sorted(glob.glob(p))] or a.cards
    hits = collections.Counter()
    examples = collections.defaultdict(list)
    both, any_, total = 0, 0, 0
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
                if a.outcome_only:
                    o = c.get("outcome") or {}
                    text = " ".join([o.get("what", ""), o.get("quote", "")])
                else:
                    text = card_text(c)
                found = set()
                for name, rx in PATTERNS.items():
                    m = rx.search(text)
                    if m:
                        found.add(name)
                        hits[name] += 1
                        if len(examples[name]) < a.show:
                            s = max(0, m.start() - 45)
                            examples[name].append(text[s:m.end() + 45].replace("\n", " "))
                if found:
                    any_ += 1
                # what a power calculation actually needs: a magnitude AND a spread
                mag = {"mean +/- spread", "percent change", "fold change", "difference+unit"} & found
                spread = {"mean +/- spread", "named sd or se"} & found
                if mag and spread:
                    both += 1

    if not total:
        sys.exit("no cards read: check --cards")
    pct = lambda n: f"{n:6d}  {100.0 * n / total:5.1f}%"
    print(f"cards read: {total}  (files: {len(files)})\n")
    for name, _ in PATTERNS.items():
        print(f"  {name:18} {pct(hits[name])}")
    print(f"\n  {'any of them':18} {pct(any_)}")
    print(f"  {'magnitude + spread':18} {pct(both)}   <- what a power calculation needs from one card")
    for name in PATTERNS:
        if examples[name]:
            print(f"\n--- {name} ---")
            for e in examples[name]:
                print("   ", " ".join(e.split()))


if __name__ == "__main__":
    main()
