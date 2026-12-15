"""Train InkCalc's handwritten symbol classifier.

Data: isolated handwritten symbols from Google's MathWriting dataset
(CC BY-NC-SA 4.0), optionally plus symbols harvested from its expressions
(harvest.py). Usage:
    python train.py --symbols DIR [--harvest FILE.npz] --out symbol-net.bin
Writes the weights in the format NeuralSymbolClassifier reads and prints
held-out accuracy. The held-out set is a fixed 20% of the samples.
"""
import argparse, glob, hashlib, json, os, struct, sys, time
from multiprocessing import Pool
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F
from common import LABELS, MW_MAP, parse_inkml, rasterize, features, augment

def load_symbols(d):
    out = []
    for f in sorted(glob.glob(os.path.join(d, "*.inkml"))):
        label, strokes = parse_inkml(open(f, encoding="utf-8").read())
        if label in MW_MAP and strokes:
            out.append((MW_MAP[label], strokes, os.path.basename(f)))
    return out

def is_test(name):
    return int(hashlib.md5(name.encode()).hexdigest(), 16) % 5 == 0

def render(args):
    strokes, seed, n_aug = args
    rng = np.random.default_rng(seed)
    imgs, feats = [rasterize(strokes)], [features(strokes)]
    for _ in range(n_aug):
        s = augment(strokes, rng)
        imgs.append(rasterize(s)); feats.append(features(s))
    return np.stack(imgs), np.stack(feats)

class Net(nn.Module):
    def __init__(self, n):
        super().__init__()
        self.c1 = nn.Conv2d(1, 16, 3, padding=1)
        self.c2 = nn.Conv2d(16, 32, 3, padding=1)
        self.f1 = nn.Linear(32 * 7 * 7 + 5, 96)
        self.f2 = nn.Linear(96, n)
    def forward(self, x, f):
        x = F.max_pool2d(F.relu(self.c1(x)), 2)
        x = F.max_pool2d(F.relu(self.c2(x)), 2)
        x = torch.cat([x.flatten(1), f], 1)
        return self.f2(F.dropout(F.relu(self.f1(x)), 0.3, self.training))

def export(net, path):
    with open(path, "wb") as fh:
        fh.write(b"ICSN")
        fh.write(struct.pack("<I", 1))
        labels = "\n".join(LABELS).encode()
        fh.write(struct.pack("<I", len(labels))); fh.write(labels)
        for t in [net.c1.weight, net.c1.bias, net.c2.weight, net.c2.bias, net.f1.weight, net.f1.bias, net.f2.weight, net.f2.bias]:
            a = t.detach().cpu().numpy().astype("<f4").ravel()
            fh.write(struct.pack("<I", a.size)); fh.write(a.tobytes())

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", required=True)
    ap.add_argument("--harvest")
    ap.add_argument("--eval", help="harvested symbols from the valid/test splits (other writers)")
    ap.add_argument("--aug", type=int, default=40)
    ap.add_argument("--epochs", type=int, default=12)
    ap.add_argument("--out", default="symbol-net.bin")
    a = ap.parse_args()
    torch.manual_seed(0)
    samples = load_symbols(a.symbols)
    train = [s for s in samples if not is_test(s[2])]
    test = [s for s in samples if is_test(s[2])]
    print(f"symbols: {len(train)} train, {len(test)} held out", flush=True)
    t0 = time.time()
    with Pool(4) as p:
        tr = p.map(render, [(s[1], i, a.aug) for i, s in enumerate(train)], chunksize=8)
        te = p.map(render, [(s[1], 0, 0) for s in test], chunksize=8)
    X = np.concatenate([r[0] for r in tr]); Fe = np.concatenate([r[1] for r in tr])
    Y = np.concatenate([[LABELS.index(s[0])] * (a.aug + 1) for s in train])
    if a.harvest:
        h = np.load(a.harvest)
        X = np.concatenate([X, h["x"]]); Fe = np.concatenate([Fe, h["f"]]); Y = np.concatenate([Y, h["y"]])
        print(f"harvested: {len(h['y'])}", flush=True)
    Xt = np.concatenate([r[0] for r in te]); Ft = np.concatenate([r[1] for r in te])
    Yt = np.array([LABELS.index(s[0]) for s in test])
    print(f"rendered {len(Y)} training images in {time.time()-t0:.0f}s", flush=True)
    X = torch.tensor(X).unsqueeze(1); Fe = torch.tensor(Fe); Y = torch.tensor(Y)
    Xt = torch.tensor(Xt).unsqueeze(1); Ft = torch.tensor(Ft); Yt = torch.tensor(Yt)
    net = Net(len(LABELS))
    opt = torch.optim.Adam(net.parameters(), 2e-3)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, a.epochs)
    for ep in range(a.epochs):
        net.train()
        perm = torch.randperm(len(Y))
        for i in range(0, len(Y), 256):
            idx = perm[i:i + 256]
            loss = F.cross_entropy(net(X[idx], Fe[idx]), Y[idx], label_smoothing=0.05)
            opt.zero_grad(); loss.backward(); opt.step()
        sched.step()
        net.eval()
        with torch.no_grad():
            pr = net(Xt, Ft)
            acc = (pr.argmax(1) == Yt).float().mean().item()
            top3 = (pr.topk(3, 1).indices == Yt[:, None]).any(1).float().mean().item()
        print(f"epoch {ep+1}: loss {loss.item():.3f} held-out top-1 {acc*100:.1f}% top-3 {top3*100:.1f}%", flush=True)
    if a.eval:
        e = np.load(a.eval)
        Xe, Fe2, Ye = torch.tensor(e["x"]).unsqueeze(1), torch.tensor(e["f"]), torch.tensor(e["y"])
        with torch.no_grad():
            pr = net(Xe, Fe2)
        acc = (pr.argmax(1) == Ye).float().mean().item()
        top3 = (pr.topk(3, 1).indices == Ye[:, None]).any(1).float().mean().item()
        print(f"valid/test expressions ({len(Ye)} symbols): top-1 {acc*100:.1f}% top-3 {top3*100:.1f}%")
        Xt, Ft, Yt = Xe, Fe2, Ye
    with torch.no_grad():
        pred = net(Xt, Ft).argmax(1)
    conf = {}
    for t, p in zip(Yt.tolist(), pred.tolist()):
        if t != p: conf[f"{LABELS[t]}→{LABELS[p]}"] = conf.get(f"{LABELS[t]}→{LABELS[p]}", 0) + 1
    print("confusions:", sorted(conf.items(), key=lambda kv: -kv[1])[:12])
    export(net, a.out)
    print("wrote", a.out, os.path.getsize(a.out), "bytes")

if __name__ == "__main__":
    main()
