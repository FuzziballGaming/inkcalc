# Recording a handwriting dataset

Recognition accuracy on real handwriting is unknown until real handwriting is measured. This format lets `inkeval` measure it.

## Format

A JSON array. Each sample is one written expression:

```json
[
  {
    "expected": "12×3=",
    "writer": "owner",
    "strokes": [
      [[x, y, t], [x, y, t], ...],
      ...
    ]
  }
]
```

* Coordinates are in points, y grows downward. `t` (seconds) is optional.
* `expected` uses the recognizer's text form (see `InkExpression.text`): digits, ASCII `-` for minus, `+ × ÷ / ( ) = . ,`, the letters `x y z a b c`, `π`, `√`. Stacked fractions, exponents and radicals appear with the parentheses and `^` that the layout analyzer inserts, so check one recognized example before labelling many.
* The current symbol set is limited to these labels. Expressions using other letters or symbols will count as misses.

## Running

```sh
swift run -c release --package-path Packages/InkCalcKit inkeval dataset samples.json
```

It prints expression accuracy, every miss, and latency on the machine it runs on (which is not an iPad).

## Collecting

A debug export of selected strokes to this format is planned in the app (TASKS.md T-042). Until then, the handwriting training screen's samples (`handwriting-samples.json`) hold single symbols only.

## Privacy

Datasets contain the writer's handwriting. Keep them out of public repositories unless the writer agrees.
