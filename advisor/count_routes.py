#!/usr/bin/env python3
"""Which simulators the corpus actually asks for, so Simitall is built in demand order.

    python3 advisor/count_routes.py --cards $BASE/advisor_pack/cards.jsonl.gz

Simitall lists pooled CRISPR screens, STARR-seq, MPRA, MeDIP, immune repertoires and compositional outcomes as
planned rather than built. Rather than guess which to build, count how often the cards record a study that would
request each one: techniques.tsv maps the cards' own vocabulary onto simulator trigger values, so every card can
be asked which routes it would switch on.

Two numbers per route and they answer different questions:

  corpus %   how much of the literature does this kind of study -- what gets built matters for everyone.
  verified   only cards whose quote survived checking, which is the honest denominator.

A route asked for by 0.1% of the corpus is not worth a simulator; one asked for by 15% with no simulator behind it
is the next thing to build. Reports only, writes nothing.
"""
import argparse, collections, glob, gzip, json, sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import paths  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cards", nargs="+", required=True)
    a = ap.parse_args()

    files = [f for p in a.cards for f in sorted(glob.glob(p))] or a.cards
    want = collections.Counter()      # simitall trigger value -> cards that would ask for it
    raw = collections.Counter()       # the card's own word, including ones techniques.tsv does not map
    unmapped = collections.Counter()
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
                t = c.get("techniques") or {}
                # already verified if present: verify_techniques drops the rest (unlike population, kept and marked)
                kinds = [("assay", x.get("kind")) for x in (t.get("assays") or [])]
                kinds += [("analysis", x.get("kind")) for x in (t.get("analyses") or [])]
                pop = t.get("population") or {}
                if pop.get("verified"):
                    kinds.append(("population", pop.get("kind")))
                seen = set()
                for field, kind in kinds:
                    if not kind or kind in ("not_stated", "other", "not_applicable"):
                        continue
                    raw[f"{field}:{kind}"] += 1
                    hit = paths.SIM.get((field, kind))
                    if hit:
                        seen.add(hit[1])
                    else:
                        unmapped[f"{field}:{kind}"] += 1
                for v in seen:
                    want[v] += 1

    if not total:
        sys.exit("no cards read: check --cards")
    print(f"cards read: {total}\n")
    print("  simulators the corpus asks for (techniques.tsv -> simulators.tsv trigger value):")
    for v, n in want.most_common():
        print(f"    {v:18} {n:6d}  {100.0 * n / total:5.1f}%")
    print("\n  the cards' own words, including kinds techniques.tsv maps to no simulator:")
    for v, n in raw.most_common(30):
        mark = "  <- no simulator mapping" if v in unmapped else ""
        print(f"    {v:34} {n:6d}  {100.0 * n / total:5.1f}%{mark}")


if __name__ == "__main__":
    main()
