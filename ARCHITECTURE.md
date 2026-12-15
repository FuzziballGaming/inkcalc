# Architecture

## Goals that shape the design

1. Run well on an A9X with 2 GB RAM at 60 Hz, on iPadOS 16. No iOS 17+ APIs, no Neural Engine dependency.
2. Everything offline and on device.
3. The hard logic (math, recognition, storage) must be testable without a Mac or an iPad. It lives in a plain Swift package that builds on Linux.
4. Recognition is a replaceable module behind a protocol, so a better recognizer can be dropped in later without touching the UI.

## Modules

```
                 ┌──────────────────────────── InkCalc (iOS app) ─────────────────────────────┐
                 │ LibraryView ── NotebookViewController ── PageCanvasView (PKCanvasView)      │
                 │                     │            └─ PaperView (CATiledLayer), AnswerView,  │
                 │                     │               TextBoxView, GraphView, ToolbarView     │
                 │                 PageSession  (debounced recognition, recalculation, autosave)│
                 └─────────────┬────────────────────┬───────────────────────┬──────────────────┘
                               │                    │                       │
                     InkRecognition           NotebookCore              MathEngine
                 (strokes → InkExpression)  (models, storage,        (parse, evaluate,
                                             MathSheet, PageCalculator,  solve, format)
                                             GraphSampler)  ────────────►
```

* **MathEngine** has no dependencies besides Foundation. **InkRecognition** depends on nothing in the project. **NotebookCore** depends on MathEngine and InkRecognition (it stores recognized expressions and runs them through the engine).
* The app owns everything that needs UIKit, PencilKit or SwiftUI. `StrokeConversion.swift` is the only place that turns `PKStroke` into the package's `InkStroke`.
* Dependencies are passed in through `AppEnvironment` (repository, recognizer, template store, thumbnail cache). Protocols: `DocumentRepository`, `HandwritingRecognizer`, `SymbolClassifier`, `EvaluationEnvironment`.

## Data flow for one calculation

1. The user lifts the pencil. `PKCanvasViewDelegate.canvasViewDrawingDidChange` fires.
2. `PageSession` waits 350 ms of inactivity, increments a generation counter and converts the drawing's strokes to `InkStroke`s (point positions, timestamps and a stable key derived from creation date, point count and bounds).
3. Off the main thread, `MathInkRecognizer`:
   1. groups strokes into lines (`LineGrouper`, union-find on vertical overlap, with fraction bars linking the lines above and below),
   2. skips lines that cannot contain `=` unless the user selected them explicitly,
   3. segments each line into symbols by dynamic programming over time-ordered strokes (up to 4 strokes per symbol, symbols must be connected or stacked),
   4. classifies each candidate stroke group with `HybridSymbolClassifier`: a small convolutional network (`NeuralSymbolNet`, 28×28 raster plus shape features, with a "not a symbol" class that steers the segmentation search), blended with `$P` matching against the user's own samples,
   5. runs `LayoutAnalyzer` to build 2D structure (fractions, superscripts, radicals, `=` from two bars, `÷`, decimal point vs multiplication dot, `x` vs `×`),
   6. returns `InkExpression`s with text, per-symbol alternatives, confidence and the stroke keys used. Results are cached per line signature, so unchanged lines are not re-recognized.
4. If the generation counter changed while this ran, the result is dropped.
5. `ExpressionTracker` matches new expressions to existing `ExpressionRecord`s (same `=` strokes, or stroke-key Jaccard ≥ 0.5), so an expression keeps its identity, position, corrections and hidden state while it is edited.
6. `PageCalculator` builds a `MathSheet` in reading order and evaluates it. The sheet resolves dependencies between lines (definitions can appear in any order), detects cycles and gives each line an `AnswerDisplay`.
7. The canvas renders an `AnswerView` for each display, baseline-aligned after the `=`.
8. Autosave writes the page 1.5 s later on a serial queue.

## Math engine

* **Numbers.** `BigInt` (32-bit limbs) and `Rational` give exact results for `+ − × ÷`, integer powers, and exact roots. Beyond 2048 bits, or for transcendental functions, values fall back to `Double`. `Number` is exact, real or complex; complex only when the notebook allows it.
* **Parsing.** A Pratt parser with these binding powers:

| Operator | Binding | Notes |
|---|---|---|
| `+` `−` | 10 | left-assoc |
| `×` `÷` `/` implicit multiplication | 20 | `1/2x` = `(1/2)·x` (D-004) |
| unary `−` | 25 | `−2^2` = −4 |
| `^` | 30 | right-assoc, `2^3^2` = 512 |
| postfix `!` `%` `°` | 40 | |
| bare function argument (`sin 2x`) | 19 | stops at the next function name |

  Identifiers are split using the names that are defined (`xy` is `x·y` unless `xy` is defined). Subscripts are all digits or all letters (`v_0`, `x_max`).
* **Statements.** A line is an evaluation (`2+3=`), an assignment (`a = 5`), a function definition (`f(x) = x^2`), an equation (`2x+1 = 7`, solved only when asked), or a system (lines joined by `;`).
* **Solver.** Polynomial equations of degree ≤ 2 are solved exactly (with surds), higher degree with the rational root theorem then numeric bracketing; other equations numerically; linear systems by Gaussian elimination.
* **Formatting.** Exact fractions when the denominator is small, 10 significant digits otherwise, scientific notation at ≥ 10¹² or < 10⁻⁵.

## Notebook storage

```
Application Support/InkCalc/
  library.json                    folders, notebook summaries, recents
  handwriting-samples.json        personalization samples
  Notebooks/<notebook-id>/
    notebook.json                 metadata, settings, page order
    thumbnail.png
    pages/<page-id>.json          page model (expressions, text boxes, graphs, images)
    pages/<page-id>.drawing       PKDrawing data
    assets/                       inserted images
```

Every write is atomic, and the previous version is kept as `.bak`. On load, a damaged file falls back to its backup, and a damaged `library.json` is rebuilt from the notebook folders. Exported notebooks are a single JSON archive (`.inkcalc`, format `inkcalc-notebook` v1); import assigns new IDs.

## Rendering

`PKCanvasView` draws the ink. Paper is a `CATiledLayer` view inserted below the ink, and answers, text boxes, graphs and images sit in an overlay; both are subviews of the canvas with a transform kept in sync with zoom and scroll, so they stay attached to the ink at every zoom level. Tiling keeps memory flat on large pages.

## Recognition strategy and alternatives considered

| Option | Verdict |
|---|---|
| Vision text recognition (`VNRecognizeTextRequest`) | Recognizes text lines, not 2D math (fractions, exponents). Needs a raster image, slow on A9X. Not used. |
| PencilKit | Has no recognition API on iPadOS 16. Used only for ink capture. |
| Apple Math Notes / Scribble | iPadOS 18 only and not exposed as an API. Not available. |
| Commercial SDK (MyScript iink) | Strong math recognition but paid licence and an account. Not used without the owner's approval. |
| Open-source handwritten math expression models (e.g. CROHME-trained encoder–decoders) | Good accuracy, but typically tens of MB, need Core ML conversion and careful licence and memory checks on A9X. Candidate for a later backend. |
| Own Core ML symbol classifier | Would need a labelled dataset that this project does not yet have. Candidate for later. |
| v0.1 first build: `$P` point-cloud classifier with hand-drawn prototypes | Measured afterwards on real handwriting (MathWriting): 52% of single symbols right. Too weak; replaced. |
| **Current: small CNN trained on MathWriting + geometric segmentation and layout + `$P` on the user's own samples** | 160k weights, plain Swift inference (no Core ML or Neural Engine), same results on Linux and iPad. 87.8% of single symbols right for writers it was not trained on; whole expressions 53.1% (was 26.5%). See D-016. |

The recognizer sits behind `HandwritingRecognizer`, so a Core ML backend can replace it and be compared using `inkeval` on the same dataset (see `Documentation/RecognitionDataset.md`).

Low-confidence results (below 0.5) are shown as "needs confirmation" with alternatives, instead of guessing silently.
