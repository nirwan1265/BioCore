#!/usr/bin/env python3
"""Candidate topic_term rows mined from the corpus's own abstracts.

    python3 advisor/mine_topic_terms.py --abstracts $BASE/advisor_index/abstracts_*.jsonl \
        --rules ../BioDesignGPT/inst/agent/rules.tsv --out candidates.tsv

rules.tsv maps the words a researcher asks in to the words papers write in ("heavy rain" -> waterlogging,
flooding, submergence). All 946 rows were written by hand, and a question whose wording the table does not
cover reaches no papers: "cold susceptibility" had to match cards that say "cold tolerance". The abstracts are
where papers say what they are about, so they can propose what the table is missing.

Two modes, both of which only ever propose:

  expand (default)  For each head already in the table, take the abstracts that mention it or one of its known
                    words, and find the phrases far commoner there than in the corpus at large. Lift is that
                    ratio. A phrase has to clear --min-count inside the topic before its lift is believed.
  alias             The abbreviation a paper introduces for a thing and then uses throughout: "southern corn
                    rust (SCR)", "gene co-expression network analysis (WGCNA)". These are the names a reader
                    would never type and no multi-word search can reach, and papers state the pair outright.
                    Multi-word synonyms are expand's job, so the short side here is one token.

Neither writes to rules.tsv. The output is a review file: a synonym nobody checked silently widens every
search that touches its head, and that is the table's whole value. Add the rows you believe by hand.
"""
import argparse, collections, json, re, sys

TOKEN = re.compile(r"[a-z][a-z-]{2,}")
# "X (Y)" and "X, also known as Y". A bare "or" was tried and dropped: "alone or combination", "either alone
# or combined", "80 years or older" are not a thing being named twice, and they outnumbered the real pairs.
# The left side runs to 70 characters because "porcine reproductive and respiratory syndrome virus (PRRSV)"
# was being clipped to "and respiratory syndrome virus".
ALIAS = [re.compile(r"\b([a-z][a-z -]{4,70}?)\s*\(\s*([a-z][a-z/-]{2,40}?)\s*\)"),
         re.compile(r"\b([a-z][a-z -]{4,70}?),?\s+(?:also (?:known as|called)|a\.k\.a\.)\s+([a-z][a-z -]{4,40}?)\b")]


def read_abstracts(paths, limit=0):
    """The abstract of every paper, lowercased. fetch_abstracts.py writes one JSON object per line."""
    n = 0
    for p in paths:
        for line in open(p, encoding="utf-8"):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            t = (d.get("abstract") or d.get("text") or "").strip().lower()
            if t:
                yield t
                n += 1
                if limit and n >= limit:
                    return


def read_heads(rules):
    """head -> the words the table already gives for it."""
    out = {}
    for line in open(rules, encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) >= 4 and p[0] == "topic_term":
            out[p[1].strip().lower()] = [w.strip().lower() for w in p[3].split(";") if w.strip()]
    return out


# brackets and commas break a phrase as a full stop does: papers write "southern corn rust (SCR)" and the
# acronym was gluing onto the word before it, proposing "rust scr" as a name for the topic
SENT = re.compile(r"[.;:!?,()\[\]]+")


def sentences(text):
    """Phrases are not formed across a full stop: "cold tolerance. maize was grown" was proposing "tolerance
    maize" as a name for the topic."""
    return [TOKEN.findall(s) for s in SENT.split(text)]


def ngrams(toks, common, core, lo=2, hi=3):
    """Phrases of 2 to 3 words that neither start nor end on one of the corpus's commonest words, and that never
    contain one of the very commonest at all, so 'of the leaf' and 'stress and chilling' never become candidates.
    Both lists are the corpus's own rather than a stopword list written here, because what counts as filler
    differs between fields; the inner list is far shorter so that a real term like 'nitrogen use efficiency'
    survives having a common word in the middle of it."""
    for n in range(lo, hi + 1):
        for i in range(len(toks) - n + 1):
            g = toks[i:i + n]
            if g[0] not in common and g[-1] not in common and not (core & set(g[1:-1])):
                yield " ".join(g)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--abstracts", nargs="+", required=True)
    ap.add_argument("--rules", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--mode", choices=["expand", "alias"], default="expand")
    ap.add_argument("--min-count", type=int, default=15, help="times a phrase must occur inside the topic")
    ap.add_argument("--min-lift", type=float, default=4.0, help="how much commoner inside the topic than outside")
    ap.add_argument("--top", type=int, default=12, help="candidates kept per head")
    ap.add_argument("--common", type=int, default=200, help="how many of the commonest words count as filler")
    ap.add_argument("--limit", type=int, default=0, help="read only this many abstracts (for a quick check)")
    a = ap.parse_args()

    texts = [t for t in read_abstracts(a.abstracts, a.limit)]
    print(f"{len(texts)} abstracts", file=sys.stderr)
    if not texts:
        sys.exit("no abstracts read: check --abstracts and that the file has an 'abstract' field")
    heads = read_heads(a.rules)
    print(f"{len(heads)} topic_term heads in the table", file=sys.stderr)

    if a.mode == "alias":
        pairs = collections.Counter()
        for t in texts:
            for rx in ALIAS:
                for m in rx.finditer(t):
                    x, y = (" ".join(TOKEN.findall(m.group(i))) for i in (1, 2))
                    if x and y and x != y and len(x.split()) <= 4 and len(y.split()) <= 4:
                        pairs[(x, y)] += 1
        known = {w for ws in heads.values() for w in ws} | set(heads)
        with open(a.out, "w", encoding="utf-8") as f:
            f.write("count\tphrase\tabbreviation\tin_table\n")
            for (x, y), n in pairs.most_common():
                if n >= a.min_count:
                    f.write(f"{n}\t{x}\t{y}\t{'yes' if x in known or y in known else ''}\n")
        print(f"wrote {a.out}", file=sys.stderr)
        return

    toks = [sentences(t) for t in texts]
    unigram = collections.Counter(w for ss in toks for s in ss for w in s)
    common = {w for w, _ in unigram.most_common(a.common)}
    core = {w for w, _ in unigram.most_common(max(2, a.common // 8))}
    grams = lambda ss: {g for s in ss for g in ngrams(s, common, core)}
    # --common has to suit the corpus: these should be function words and the generic words of any paper. If a
    # word of your subject is in here, the list is too long and a real name for the topic is being filtered out.
    shown = [w for w, _ in unigram.most_common(a.common)]
    print("filler words (%d): %s" % (len(common), ", ".join(shown[:25]) + (" ..." if len(shown) > 25 else "")),
          file=sys.stderr)
    print("  next words, which are NOT filler: %s" % ", ".join(w for w, _ in unigram.most_common(a.common + 8)[a.common:]),
          file=sys.stderr)
    base = collections.Counter()
    for ss in toks:
        base.update(grams(ss))
    n_all = len(texts)

    rows = []
    for head, known in sorted(heads.items()):
        # whole words only: the table's short synonyms are real ("sla" for specific leaf area, "lai" for leaf
        # area index) and a plain substring test found them inside "translation" and "explained", so every
        # ribosome paper joined the specific-leaf-area topic and brought its vocabulary with it
        try:
            want = re.compile("|".join(r"\b" + re.escape(w) + r"\b" for w in [head] + known))
        except re.error:
            continue
        hit = [i for i, t in enumerate(texts) if want.search(t)]
        if len(hit) < a.min_count:
            continue
        inside = collections.Counter()
        for i in hit:
            inside.update(grams(toks[i]))
        seen = {head, *known}
        kept = []
        for p, c in inside.most_common():
            if c < a.min_count or p in seen or any(p in s or s in p for s in seen):
                continue
            # "cold acclimation" and "cold acclimation response" occur in the same papers; the longer one adds
            # nothing to a search that already has the shorter, so only the shorter is proposed
            if any(p in k and c <= kc for k, kc in kept):
                continue
            kept = [(k, kc) for k, kc in kept if not (k in p and kc <= c)]
            lift = (c / len(hit)) / max(base[p] / n_all, 1e-9)
            if lift >= a.min_lift:
                kept.append((p, c))
                rows.append((head, p, c, len(hit), base[p], round(lift, 1)))
            if len(kept) >= a.top:
                break

    rows.sort(key=lambda r: (-r[5], r[0]))
    with open(a.out, "w", encoding="utf-8") as f:
        f.write("head\tcandidate\tin_topic\ttopic_papers\tin_corpus\tlift\n")
        for r in rows:
            f.write("\t".join(str(x) for x in r) + "\n")
    print(f"{len(rows)} candidates over {len({r[0] for r in rows})} heads -> {a.out}", file=sys.stderr)
    print("review them, then paste the ones you believe into rules.tsv as:", file=sys.stderr)
    print("  topic_term<TAB><head><TAB>words<TAB>word; word; word<TAB><note><TAB>advisor", file=sys.stderr)


if __name__ == "__main__":
    main()
