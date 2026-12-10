#!/usr/bin/env python3
"""One line per question across advisor runs, so a night's reports can be read at a glance.

    python3 advisor/summarize_runs.py $BASE/advisor_runs/paths_qn*/report.md
    python3 advisor/summarize_runs.py --flagged $BASE/advisor_runs/paths_qn*/report.md   # only questions with a flag

Counts the markers the advisor writes itself: routes, routes with no evidence, thin routes, routes that miss a
part of the question, steps BioCore wrote rather than found, and numbers a step states that its cited study never
gave. It judges nothing; it only tallies what the report already says, so the reading can start with the worst.
"""
import argparse, re, sys

MARK = [("no_studies", "No study in our papers is on these topics"),
        ("thin", "Thin route:"),
        ("missing_part", "No study on this route works on the"),
        ("suggested_step", "(BioCore's suggestion)"),
        ("loose_number", "not in the cited study, so BioCore wrote it"),
        ("defaults", "Not stated by any study on this route:"),
        ("stages", "stages of one study"),
        ("widened", "the search was widened to")]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("reports", nargs="+")
    ap.add_argument("--flagged", action="store_true", help="only questions with something worth looking at")
    a = ap.parse_args()
    rows, totals = [], {k: 0 for k, _ in MARK}
    for path in a.reports:
        text = open(path, encoding="utf-8").read()
        for block in text.split("\n## Q")[1:]:
            q = block.split("\n", 1)[0].strip()
            n = {k: block.count(v) for k, v in MARK}
            n["routes"] = len(re.findall(r"^\*\*Route [A-Z]:", block, re.M))
            for k in totals:
                totals[k] += n[k]
            rows.append((q, n, path))
    worst = lambda n: (n["no_studies"], n["thin"] + n["missing_part"], n["suggested_step"] + n["loose_number"])
    rows.sort(key=lambda r: worst(r[1]), reverse=True)
    for q, n, path in rows:
        flags = " ".join(f"{k}={n[k]}" for k, _ in MARK if n[k])
        if a.flagged and not flags:
            continue
        print(f"{n['routes']} routes | {flags or 'clean':<60} | {q[:90]}")
    print(f"\n{len(rows)} questions over {len(a.reports)} report(s)")
    print("  " + "  ".join(f"{k}={v}" for k, v in totals.items() if v))


if __name__ == "__main__":
    main()
