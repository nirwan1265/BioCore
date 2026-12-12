#!/usr/bin/env python3
"""Did the reader find effect sizes? Run this on a v5 pilot shard before spending GPU hours on all sixteen.

    python3 advisor/check_effects.py --cards $BASE/advisor_index/paths_v5pilot_<job>.jsonl

cards v5 asks for outcome.effect (value, unit, basis, spread, spread_kind, n_per_group, baseline, quote), and
paths.verify_effect keeps a number only where it appears in a quote that is the paper's own. The question this
answers is whether the reader can find those numbers at all, which decides what Biodes does about power:

  spread found often   -> the literature can supply power.residual_sd; re-card all sixteen shards.
  spread rarely found  -> it cannot, and Biodes asks the researcher for both numbers. Worth knowing after one
                          shard rather than sixteen.

The line to read is "spread (sd or se)": a residual SD is the half of a power calculation that transfers
between studies. A magnitude does not transfer the same way -- the difference a researcher needs to detect is
theirs to choose -- so a high value rate with a low spread rate is still the "ask the researcher" answer.

Prints the false positives too (a spread whose quote is a growing condition or a reagent), because those are
what sank the v4 text mining and the prompt was rewritten to exclude them.
"""
import argparse, collections, glob, gzip, json, re, sys

# what a spread must NOT be about: the three categories that made 4.9% of v4 cards look like they had effects
NOT_AN_EFFECT = re.compile(
    r"\b(deg\s?C|°C|photoperiod|humidity|light\s*:\s*dark|housed|acclimat|"
    r"body\s*weight|initial\s*weight|weighing|aged?\s|parity|"
    r"Tris|NaCl|HCl|buffer|agarose|methanol|PFA|EMS|TCA|medium|dilution|dissolved|"
    r"incubat|centrifug|resuspend|sterilis|steriliz)", re.I)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cards", nargs="+", required=True)
    ap.add_argument("--show", type=int, default=12)
    a = ap.parse_args()

    files = [f for p in a.cards for f in sorted(glob.glob(p))] or a.cards
    n = collections.Counter()
    kinds, units, bases = collections.Counter(), collections.Counter(), collections.Counter()
    good, suspect, measures = [], [], []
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
                o = c.get("outcome") or {}
                # measure is checked for every card, v4 ones included: it is the other half of v5 and the
                # reason a sentence reached Simitall as the name of the trait to simulate
                m = (o.get("measure") or "").strip()
                if m:
                    measures.append(m)
                e = o.get("effect")
                if e is None:
                    n["no effect field (v4 card)"] += 1
                    continue
                n["has effect field"] += 1
                if e.get("verified"):
                    n["verified"] += 1
                val, sp = (e.get("value") or "").strip(), (e.get("spread") or "").strip()
                if val:
                    n["value"] += 1
                    bases[e.get("basis") or "?"] += 1
                    units[(e.get("unit") or "").strip() or "(none)"] += 1
                if sp and (e.get("spread_kind") or "") in ("sd", "se"):
                    n["spread (sd or se)"] += 1
                    kinds[e.get("spread_kind")] += 1
                if val and sp:
                    n["value + spread"] += 1
                if (e.get("n_per_group") or "").strip():
                    n["n per group"] += 1
                q = e.get("quote") or ""
                if sp or val:
                    (suspect if NOT_AN_EFFECT.search(q) else good).append(
                        f"[{val or '-':>8} {(e.get('unit') or '-'):<6} {(e.get('basis') or '-'):<9}"
                        f" +/-{sp or '-':>7} {e.get('spread_kind') or '-':<4}] {' '.join(q.split())[:150]}")

    if not total:
        sys.exit("no cards read: check --cards")
    pct = lambda k: f"{n[k]:6d}  {100.0 * n[k] / total:5.1f}%"
    print(f"cards read: {total}  (files: {len(files)})\n")
    for k in ("no effect field (v4 card)", "has effect field", "verified", "value",
              "spread (sd or se)", "value + spread", "n per group"):
        print(f"  {k:26} {pct(k)}")
    print(f"\n  spread kinds: {dict(kinds)}")
    print(f"  bases:        {dict(bases)}")
    print(f"  top units:    {dict(units.most_common(8))}")

    if suspect:
        print(f"\n  !! {len(suspect)} of {len(good) + len(suspect)} effects quote a growing condition, a body "
              f"weight or a reagent. These are what the v5 prompt tells the reader to skip; if this share is "
              f"high the prompt is not landing.")
        for s in suspect[:a.show]:
            print("   ", s)
    print(f"\n--- effects that look real ({len(good)}) ---")
    for s in good[:a.show]:
        print("   ", s)

    # measure should now be a column header, not a sentence. The v4 complaint was measures like
    # "Ca2+ deficiency significantly decreased root and shoot Ca, potassium (K), and".
    if measures:
        avg = sum(len(m) for m in measures) / len(measures)
        # Length is the wrong test now. maxLength is 60, so a clipped list CANNOT exceed 70 and the old
        # "over 70" number is guaranteed to read 0.0% whether or not the reader named one quantity. Ask
        # directly instead: a measure is a column header, so a comma or a trailing conjunction is a list.
        listish = [m for m in measures if m.count(",") >= 1 or re.search(r"\b(and|plus)$|[,;]$", m)]
        cut = [m for m in measures if re.search(r"\b(and|or|the|of|in|with|to|a)$|[,;]$", m)]
        cjk = [m for m in measures if re.search(r"[\u3000-\u9fff\uac00-\ud7af]", m)]
        pct = lambda xs: f"{len(xs):6d}  {100.0 * len(xs) / len(measures):5.1f}%"
        print(f"\n--- measure: mean {avg:.0f} chars, {len(measures)} measures ---")
        print(f"  {'a list (has a comma)':24} {pct(listish)}   <- should be one quantity, a column header")
        print(f"  {'clipped mid-phrase':24} {pct(cut)}   <- ran into maxLength 60")
        print(f"  {'non-Latin characters':24} {pct(cjk)}")
        if listish:
            print("\n--- measures that are lists ---")
            for m in sorted(listish, key=len, reverse=True)[:a.show]:
                print("   ", m)
        if cjk:
            print("\n--- measures with non-Latin characters ---")
            for m in cjk[:a.show]:
                print("   ", m)


if __name__ == "__main__":
    main()
