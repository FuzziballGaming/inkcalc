# Training the symbol classifier

Produces `Packages/InkCalcKit/Sources/InkRecognition/Resources/symbol-net.bin`.
Runs on CPU in a few minutes (no GPU needed).

```sh
python3 -m venv venv && venv/bin/pip install torch numpy
# MathWriting (2.9 GB; CC BY-NC-SA 4.0). Only symbols/, train/, valid/, test/ are used.
curl -L https://storage.googleapis.com/mathwriting_data/mathwriting-2024.tgz | tar -xz
venv/bin/python harvest.py --dirs mathwriting-2024/train --out harvest-train.npz --cap 3000 --aug 4
venv/bin/python harvest.py --dirs mathwriting-2024/valid mathwriting-2024/test --out harvest-eval.npz --cap 400
venv/bin/python train.py --symbols mathwriting-2024/symbols --harvest harvest-train.npz \
    --eval harvest-eval.npz --epochs 14 --out ../../Packages/InkCalcKit/Sources/InkRecognition/Resources/symbol-net.bin
```

* `common.py`: InkML parsing, the rasterizer (must match `NeuralSymbolNet.rasterize` in Swift), augmentation, label list.
* `harvest.py`: cuts single symbols out of whole handwritten expressions whose labels are flat (no fractions or exponents), by grouping strokes that overlap horizontally and pairing groups with label symbols left to right. Also produces "not a symbol" examples by merging neighbours.
* `train.py`: trains the network and writes the weights file.

Evaluate the full recognizer afterwards with
`swift run -c release --package-path Packages/InkCalcKit inkeval mwexpr mathwriting-2024/test 5000`.
The `valid` split was used for tuning; report `test`.
