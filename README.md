# InkCalc

InkCalc is a native iPad app for handwritten math. Write an expression with Apple Pencil, finish it with `=`, and the answer appears beside it in a handwriting-style font. Change what you wrote and the answer updates.

It runs entirely on the device. There are no accounts, ads, telemetry, subscriptions or network calls, and notes never leave the iPad unless you export them.

**Target:** iPadOS 16.0 and later, built and tuned for the 1st-generation iPad Pro (A9X, 2 GB RAM) running iPadOS 16.7.2 with Apple Pencil (1st gen).

## Status

Early development (version 0.1.0). See [PROGRESS.md](PROGRESS.md) for exactly what works and what has been verified, and [KNOWN_ISSUES.md](KNOWN_ISSUES.md) for what does not.

Important: the Swift package (`Packages/InkCalcKit`: math engine, recognition, storage) is compiled and unit-tested on Linux. The iPad app target (`InkCalc/`) has not yet been compiled, because it needs Xcode on macOS and the GitHub Actions pipeline has not run yet. Nothing has been tested on a physical iPad.

## Repository layout

```
project.yml                 XcodeGen spec (generates InkCalc.xcodeproj, which is not committed)
InkCalc/                    iPad app (SwiftUI + UIKit + PencilKit)
  App/                      entry point, dependency container
  Features/Library          notebooks, folders, favorites, search, import/export
  Features/Notebook         notebook screen, page session (recognition + autosave), page manager
  Features/Canvas           PencilKit canvas, paper rendering, answers, toolbar, text boxes
  Features/Calculator       answer inspector, calculation inspector panel
  Features/Graphing         graph view and editor
  Features/Export           PDF and archive export
  Features/Training         handwriting personalization
  Resources/                assets, Patrick Hand font (SIL OFL 1.1)
InkCalcTests/               app-level integration tests (need the iOS simulator)
Packages/InkCalcKit/        platform-independent Swift package
  Sources/MathEngine        exact rationals, Pratt parser, evaluator, solver, statistics, calculus
  Sources/InkRecognition    stroke grouping, $P symbol classifier, 2D layout analysis
  Sources/NotebookCore      models, file storage, dependency graph, page calculator, graph sampling
  Sources/inkeval           command-line recognition evaluation tool
  Tests/                    unit tests (run on Linux and macOS)
Scripts/                    CI helper scripts
.github/workflows/          CI (unsigned builds) and an optional signed-release workflow
Documentation/              extra design notes
```

## Quick start (Windows, no Mac)

See [BUILD.md](BUILD.md). In short: push to GitHub, let the `CI` workflow build an unsigned IPA on a macOS runner, then sign and install it with your own Apple ID or developer account.

## Documentation

| File | Contents |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Modules, data flow, recognition pipeline, math semantics |
| [DECISIONS.md](DECISIONS.md) | Decision log |
| [ROADMAP.md](ROADMAP.md) | Milestones and acceptance criteria |
| [TASKS.md](TASKS.md) | Task breakdown and status |
| [TESTING.md](TESTING.md) | Test strategy and how to run tests |
| [BUILD.md](BUILD.md) | Build types, CI, signing, install, costs |
| [PROGRESS.md](PROGRESS.md) | Current verified status |
| [KNOWN_ISSUES.md](KNOWN_ISSUES.md) | Known limitations and bugs |
| [CHANGELOG.md](CHANGELOG.md) | Changes by version |
| [CLAUDE.md](CLAUDE.md) | Working rules for AI-assisted development |

## Licenses

The recognizer's weights (`Packages/InkCalcKit/Sources/InkRecognition/Resources/symbol-net.bin`) are trained on Google's MathWriting dataset and are licensed CC BY-NC-SA 4.0 (non-commercial); see the LICENSE note beside them.


App code: proprietary to the project owner unless they choose otherwise. Patrick Hand font: SIL Open Font License 1.1 (`InkCalc/Resources/Fonts/OFL.txt`). The $P recognizer is an independent implementation of the published algorithm (Vatavu, Anthony, Wobbrock, 2012); no third-party code is included.
