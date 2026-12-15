"""Harvest labelled symbols from MathWriting's handwritten expressions.

Only expressions whose label is a flat sequence of symbols InkCalc knows
(digits, + - = ( ) . , / x y z a b c, \\times, \\div, \\pi) are used. Strokes
are grouped into symbols by horizontal overlap; an expression is kept only
when the number of groups equals the number of label symbols, and groups are
paired with symbols left to right. Optionally a classifier filters pairs
whose label is not in its top 3, to drop misaligned ones.
    python harvest.py --dirs DIR [DIR...] --out harvest.npz [--cap 3000]
"""
import argparse, glob, os, re, sys
from multiprocessing import Pool
import numpy as np
from common import JUNK, LABELS, parse_inkml, rasterize, features, augment
AUG = 0

# Single-glyph tokens. Symbols InkCalc does not classify (other letters,
# < > | ! [ ]) still occupy a group, so alignment works, but are not kept.
TOKEN = re.compile(r"\\times|\\div|\\pi|[0-9A-Za-z+\-=().,/<>|!\[\]]")
FULL = re.compile(r"^(?:\\times|\\div|\\pi|[0-9A-Za-z+\-=().,/<>|!\[\]])+$")
MAP = {"\\times": "×", "\\div": "÷", "\\pi": "π"}

def tokens(label):
    label = label.replace(" ", "")
    if not FULL.match(label):
        return None
    return [MAP.get(t, t) for t in TOKEN.findall(label)]

def groups(strokes):
    n = len(strokes)
    box = [(min(p[0] for p in s), max(p[0] for p in s), min(p[1] for p in s), max(p[1] for p in s)) for s in strokes]
    parent = list(range(n))
    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]; i = parent[i]
        return i
    for i in range(n):
        for j in range(i + 1, n):
            a, b = box[i], box[j]
            ov = min(a[1], b[1]) - max(a[0], b[0])
            wmin = max(min(a[1] - a[0], b[1] - b[0]), 1e-6)
            if ov > 0.5 * wmin:
                parent[find(i)] = find(j)
    gs = {}
    for i in range(n):
        gs.setdefault(find(i), []).append(i)
    out = [[strokes[i] for i in sorted(g)] for g in gs.values()]
    out.sort(key=lambda g: min(p[0] for s in g for p in s))
    return out

def plausible(label, g):
    n = len(g)
    if label in "=÷" and n < 2: return False
    if label in "+×" and n != 2: return False
    if label in "0123689-().,/1" and n > 2: return False
    return n <= 4

def work(path):
    try:
        label, strokes = parse_inkml(open(path, encoding="utf-8").read())
    except Exception:
        return []
    toks = tokens(label)
    if not toks or len(toks) > 14 or not strokes:
        return []
    gs = groups(strokes)
    if len(gs) != len(toks):
        return []
    if not all(plausible(t, g) for t, g in zip(toks, gs) if t in LABELS):
        return []
    rng = np.random.default_rng(abs(hash(os.path.basename(path))) % (2**32))
    out = []
    for t, g in zip(toks, gs):
        if t not in LABELS:
            continue
        variants = [g] + [augment(g, rng) for _ in range(AUG)]
        out.append([(LABELS.index(t), rasterize(v), features(v)) for v in variants])
    # Negatives: two or three neighbouring symbols merged into one group.
    for k in (2, 3):
        for i in range(0, len(gs) - k + 1, 2):
            merged = [s for g in gs[i:i + k] for s in g]
            if len(merged) <= 4:
                out.append([(LABELS.index(JUNK), rasterize(merged), features(merged))])
    return out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dirs", nargs="+", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cap", type=int, default=3000)
    ap.add_argument("--aug", type=int, default=0)
    a = ap.parse_args()
    global AUG
    AUG = a.aug
    files = sorted(f for d in a.dirs for f in glob.glob(os.path.join(d, "*.inkml")))
    print("files:", len(files), flush=True)
    counts = [0] * len(LABELS)
    X, Fs, Y = [], [], []
    with Pool(4) as p:
        for res in p.imap(work, files, chunksize=64):
            for variants in res:
                y = variants[0][0]
                if counts[y] < (a.cap * 2 if LABELS[y] == JUNK else a.cap):
                    counts[y] += 1
                    for yy, x, f in variants:
                        X.append(x); Fs.append(f); Y.append(yy)
    np.savez_compressed(a.out, x=np.stack(X), f=np.stack(Fs), y=np.array(Y))
    print("harvested:", len(Y), {LABELS[i]: c for i, c in enumerate(counts)})

if __name__ == "__main__":
    main()
