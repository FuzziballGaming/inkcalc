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

In the app: write expressions, tap any misread answer and correct its "Read as" text (or tap "It's Correct"), then use Share › Export Handwriting Samples. The file wraps the samples in an object with device and app version and every stroke on the page; `inkeval dataset` reads it directly and skips lines the user did not correct or confirm (`labeled: false`).

## Privacy

Datasets contain the writer's handwriting. Keep them out of public repositories unless the writer agrees.
