"""Shared code for training InkCalc's symbol classifier.

The rasterizer here must match `NeuralSymbolClassifier.rasterize` in
Packages/InkCalcKit/Sources/InkRecognition/NeuralSymbolClassifier.swift.
"""
import math, re
import numpy as np

SIZE = 28
BOX = 24.0

# Output class for stroke groups that are not one symbol (two symbols merged,
# and so on). It lets the segmenter's search reject wrong groupings.
JUNK = "?"
# Order defines the network's output classes. Must match the Swift side.
LABELS = list("0123456789") + ["+", "-", "×", "÷", "/", "=", "(", ")", ".", ",",
                               "x", "y", "z", "a", "b", "c", "π", "√", JUNK]
MW_MAP = {**{l: l for l in LABELS}, "\\times": "×", "\\div": "÷", "\\pi": "π", "\\sqrt": "√"}

TRACE_RE = re.compile(r'<trace id="[^"]*">(.*?)</trace>', re.S)
LABEL_RE = re.compile(r'<annotation type="label">(.*?)</annotation>', re.S)
NORM_RE = re.compile(r'<annotation type="normalizedLabel">(.*?)</annotation>', re.S)


def parse_inkml(text):
    m = LABEL_RE.search(text)
    n = NORM_RE.search(text)
    strokes = []
    for t in TRACE_RE.findall(text):
        pts = []
        for p in t.split(","):
            v = p.split()
            if len(v) >= 2:
                pts.append((float(v[0]), float(v[1]), float(v[2]) / 1000 if len(v) > 2 else 0.0))
        if pts:
            strokes.append(pts)
    label = (n.group(1) if n else (m.group(1) if m else "")).replace("&gt;", ">").replace("&lt;", "<").replace("&amp;", "&")
    return label, strokes


def features(strokes):
    xs = [p[0] for s in strokes for p in s]
    ys = [p[1] for s in strokes for p in s]
    w = max(max(xs) - min(xs), 1e-6)
    h = max(max(ys) - min(ys), 1e-6)
    a = max(-3.0, min(3.0, math.log(w / h))) / 3.0
    n = len(strokes)
    return np.array([a, n == 1, n == 2, n == 3, n >= 4], dtype=np.float32)


def rasterize(strokes):
    """Strokes are lists of (x, y, ...) tuples. Returns SIZE x SIZE float32 in [0, 1]."""
    img = np.zeros((SIZE, SIZE), dtype=np.float32)
    xs = [p[0] for s in strokes for p in s]
    ys = [p[1] for s in strokes for p in s]
    minx, maxx, miny, maxy = min(xs), max(xs), min(ys), max(ys)
    w, h = maxx - minx, maxy - miny
    m = max(w, h)
    s = BOX / m if m > 1e-6 else 1.0
    ox = (SIZE - w * s) / 2 - minx * s
    oy = (SIZE - h * s) / 2 - miny * s
    for st in strokes:
        pts = [(p[0] * s + ox, p[1] * s + oy) for p in st]
        segs = list(zip(pts, pts[1:])) if len(pts) > 1 else [(pts[0], pts[0])]
        for (ax, ay), (bx, by) in segs:
            x0 = max(0, int(math.floor(min(ax, bx) - 2)))
            x1 = min(SIZE - 1, int(math.ceil(max(ax, bx) + 2)))
            y0 = max(0, int(math.floor(min(ay, by) - 2)))
            y1 = min(SIZE - 1, int(math.ceil(max(ay, by) + 2)))
            dx, dy = bx - ax, by - ay
            ll = dx * dx + dy * dy
            for py in range(y0, y1 + 1):
                cy = py + 0.5
                for px in range(x0, x1 + 1):
                    cx = px + 0.5
                    if ll > 1e-12:
                        t = ((cx - ax) * dx + (cy - ay) * dy) / ll
                        t = 0.0 if t < 0 else (1.0 if t > 1 else t)
                    else:
                        t = 0.0
                    ex, ey = ax + t * dx - cx, ay + t * dy - cy
                    v = 1.5 - math.sqrt(ex * ex + ey * ey)
                    if v > img[py, px]:
                        img[py, px] = 1.0 if v > 1.0 else v
    return img


def augment(strokes, rng):
    ang = math.radians(rng.uniform(-12, 12))
    sh = rng.uniform(-0.25, 0.25)
    sx, sy = rng.uniform(0.75, 1.25), rng.uniform(0.75, 1.25)
    ca, sa = math.cos(ang), math.sin(ang)
    xs = [p[0] for s in strokes for p in s]
    ys = [p[1] for s in strokes for p in s]
    span = max(max(xs) - min(xs), max(ys) - min(ys), 1e-6)
    jit = span * rng.uniform(0, 0.015)
    out = []
    for s in strokes:
        o = []
        for p in s:
            x, y = p[0] * sx, p[1] * sy
            x = x + sh * y
            x, y = ca * x - sa * y, sa * x + ca * y
            o.append((x + rng.normal(0, jit), y + rng.normal(0, jit)))
        out.append(o)
    return out
