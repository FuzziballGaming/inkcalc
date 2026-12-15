# Known issues and limitations

## Verification gaps (most important)
1. **The iPad app has never been compiled.** About 3,800 lines of UIKit/SwiftUI/PencilKit code are written but need Xcode, which only CI has. Expect compile errors on the first CI run; they will be fixed before anything is called working.
2. **Nothing has run on an iPad.** No performance, memory or Pencil latency numbers exist for the target device.
3. **Recognition accuracy on real handwriting is unknown.** The only numbers are from synthetic ink generated from the recognizer's own prototypes, which is optimistic by construction (see PROGRESS.md).
4. App integration tests (`InkCalcTests`) have not run. The test target relies on the app module's linked packages; it may need explicit package dependencies.

## Recognition
- Symbol set is limited to digits, `+ − × ÷ / ( ) = . ,`, `x y z a b c`, `π`, `√`, and exponents by position. Other letters, Greek, inequalities, integrals and sums are not recognized.
- Only lines that look like they contain `=` are recognized automatically. Use the math-select tool for anything else.
- Stroke identity uses a heuristic key (creation time, point count, bounds). Rare collisions could make an answer lose its correction after an edit.
- Very messy or overlapping writing (distortion ≥ 1.5 in the synthetic test) degrades sharply.

## Math
- Not implemented yet: units, significant figures, matrices, symbolic algebra/derivatives, inference statistics, physics/chemistry helpers, formula library.
- Notebook-scoped variables: the setting exists but the page calculator only uses page scope so far.
- Derivatives and integrals are numeric.

## App
- PDF export rasterizes ink at 2× instead of writing vector paths.
- No infinite canvas yet (fixed page size, US Letter proportions).
- Answers use the Patrick Hand font, not the user's handwriting.
- No iCloud sync (by design for v0.1: local only).
