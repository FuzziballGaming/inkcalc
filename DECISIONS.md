# Decisions

Each entry: the decision, why, and what would make us revisit it.

## D-001 Native Swift, SwiftUI for chrome, UIKit + PencilKit for the canvas
SwiftUI on iPadOS 16 cannot host a performant drawing surface with precise layering, so the notebook screen is a UIKit view controller around `PKCanvasView`. Library, inspectors, settings and editors are SwiftUI. Revisit: never for v1.

## D-002 Platform-independent logic in a Swift package that builds on Linux
There is no Mac in the development setup. Keeping math, recognition and storage free of UIKit lets them be compiled and tested in a Linux container and in CI cheaply, and keeps the macOS runner minutes for the app build. Swift 5 language mode, swift-tools 5.9, so Xcode 15 and later can build it.

## D-003 XcodeGen instead of a committed .xcodeproj
A YAML project spec is reviewable and mergeable without Xcode. CI runs `xcodegen generate`. The generated project is ignored by git.

## D-004 Implicit multiplication binds like explicit multiplication
`1/2x` is `(1/2)·x`, `2π r` is `2·π·r`, and `−2^2` is −4. This follows the convention most calculators and CAS use for typed input. Handwriting usually makes intent clear through a fraction bar, which the layout analyzer turns into an explicit grouped fraction, so the ambiguity rarely arises on paper. Revisit if user testing shows students expect `1/2x = 1/(2x)`.

## D-005 Angles default to radians, per notebook setting
Exact values are returned for standard angles (`sin(π/6) = 1/2`, `sin 30°`). Degrees can be set per notebook, and `°` always means degrees.

## D-006 `0^0` is reported as indeterminate
Rather than silently returning 1. Division by zero, `log 0`, `√−1` without complex mode are reported with a plain message, never as a number.

## D-007 Page sheet semantics
Definitions are order-independent; the last definition of a name in reading order wins and earlier ones are shown as shadowed; cycles are reported on every line in the cycle; `x = x + 1` is an equation, not an assignment. Equations are solved only on request (tap Solve), so writing `x = 2x − 3` never silently changes `x`. Reading order is top-to-bottom by line, then left-to-right.

## D-008 Recognizer for v0.1: `$P` + layout analysis + personalization
See ARCHITECTURE.md, "Recognition strategy". No trained model or dataset was available, and the spec forbids inventing them. `$P` with hand-authored prototypes is small and fast on A9X, and user samples improve it per writer. Accuracy on real handwriting is not yet measured. Revisit once a recorded dataset exists (Documentation/RecognitionDataset.md): a Core ML backend can be compared with `inkeval`.

## D-009 Recognize only lines that could contain `=`, unless selected
Running full recognition on every line of prose would waste CPU on A9X and produce false answers in normal notes. Lines are cheaply screened for an `=` candidate (two short stacked horizontal strokes) first. Any ink can be calculated explicitly with the math-select tool.

## D-010 Low-confidence answers ask for confirmation
Below a confidence of 0.5 the answer shows as "needs confirmation" with alternatives in the inspector, instead of guessing.

## D-011 Storage: JSON + PKDrawing data in Application Support, atomic writes with one backup
Human-readable, easy to migrate, no database dependency. Documents are small. Each write keeps the previous file as `.bak`, and loading falls back to it if a file is damaged. Revisit if notebooks grow to hundreds of pages (consider per-page lazy loading, which is already the case for drawings).

## D-012 Quartiles use the TI-84 method (median of halves, excluding the median for odd n)
This matches what most school courses and calculators teach.

## D-013 Answers use Patrick Hand (SIL OFL 1.1)
An open-licence handwriting-style font, bundled, with a system fallback (Noteworthy). Rendering answers in the user's own handwriting is planned (ROADMAP M6).

## D-014 Unsigned IPA from CI; signing is the owner's choice
CI cannot sign without the owner's Apple credentials, and the spec forbids committing them. CI produces an unsigned IPA plus a separate, manual signed-release workflow that only runs when the owner adds signing secrets. See BUILD.md.

## D-015 Minimum deployment stays at iOS 16.0
Never raised to solve a compatibility problem. Newer APIs, if ever used, must be behind `#available` with an iOS 16 path.

## D-016 Neural symbol classifier trained on MathWriting (replaces hand-drawn `$P` prototypes)
The first device test showed poor recognition. Measured on real handwriting from Google's MathWriting dataset, the `$P` prototypes got 52% of single symbols right. A small CNN (2 conv layers, 1 hidden dense layer, ~160k weights) trained on MathWriting's isolated symbols plus ~12.8k symbols cut from its flat expressions gets 87.8% on symbols from other writers, and whole flat expressions went from 26.5% to 53.1% on the held-out `test` split. Inference is hand-written Swift (about 1.2M multiply-adds per symbol), so it needs no Core ML, runs identically in Linux tests, and does not depend on the Neural Engine. The owner approved using the data. MathWriting is CC BY-NC-SA 4.0, so the weights file carries that license (see its LICENSE note) and the app cannot be sold with it; the training pipeline in Tools/recognizer-training can retrain from other data. The user's own samples still apply through `$P`.
