# Known issues and limitations

## Verification gaps (most important)
1. **The app has only run in a simulator, and only through automated tests.** It compiles with Xcode 16.4 and its 5 integration tests pass on a recent iPad simulator, but no one has used the UI, and iOS 16 itself has not been tested.
2. **Nothing has run on an iPad.** No performance, memory or Pencil latency numbers exist for the target device.
3. **Recognition is still far from reliable.** On real handwriting from other writers (MathWriting test split) 53% of simple expressions are read exactly right and 88% of single symbols. Frequent confusions: 1 vs ( and comma, x vs ×, dots and commas. Use corrections and "Teach InkCalc My Handwriting". Not yet measured on the owner's handwriting or timed on an A9X.
4. GitHub's macOS arm64 runners are sometimes short of capacity; a job can be cancelled with "not acquired by Runner" and needs a re-run.

## Recognition
- The browser playground is a proxy, not a device test: browser touch and mouse sampling differ from PencilKit, and its WebAssembly file is a 14 MB download.
- Symbol set is limited to digits, `+ − × ÷ / ( ) = . ,`, `x y z a b c`, `π`, `√`, and exponents by position. Other letters, Greek, inequalities, integrals and sums are not recognized.
- Only lines that look like they contain `=` are recognized automatically. Use the math-select tool for anything else.
- Stroke identity uses a heuristic key (creation time, point count, bounds). Rare collisions could make an answer lose its correction after an edit.
- Very messy or overlapping writing degrades sharply.
- The recognizer's network weights are CC BY-NC-SA 4.0 (trained on Google's MathWriting): the app cannot be sold with them.

## Math
- Not implemented yet: units, significant figures, matrices, symbolic algebra/derivatives, inference statistics, physics/chemistry helpers, formula library.
- Notebook-scoped variables: the setting exists but the page calculator only uses page scope so far.
- Derivatives and integrals are numeric.

## App
- With "Finger or Stylus" input there is no palm rejection: a resting palm or wrist can leave marks. This is a hardware limit (only Apple Pencil is distinguishable from a finger). Undo removes them.
- PDF export rasterizes ink at 2× instead of writing vector paths.
- No infinite canvas yet (fixed page size, US Letter proportions).
- Answers use the Patrick Hand font, not the user's handwriting.
- No iCloud sync (by design for v0.1: local only).
