# Testing

## Rules
* Synthetic tests are labelled as synthetic. They never stand in for device tests.
* Results are reported only from real runs, with the log.
* A device test means: on the owner's iPad Pro (1st gen), iPadOS 16.7.2, with Apple Pencil.

## Layers

| Layer | What | Where it runs | Status |
|---|---|---|---|
| MathEngine unit tests | BigInt, Rational, parser precedence, evaluation, solver, statistics, calculus, all required spec cases (`RequiredCasesTests`) | Linux, macOS | Passing (Linux) |
| InkRecognition tests | synthetic ink for digits, operators, fractions, exponents, `=`, disambiguation, caching, selection | Linux, macOS | Passing (Linux) |
| NotebookCore tests | dependency graph, shadowing, cycles, storage round trip, backups and recovery, import/export, expression tracking, graph sampling | Linux, macOS | Passing (Linux) |
| App integration tests (`InkCalcTests`) | PKDrawing → recognition → answer, save/reopen, PDF export, bundled font | iPad simulator in CI | Not yet run |
| Recognizer evaluation (`inkeval`) | accuracy and latency | Linux/macOS (synthetic or recorded data) | Synthetic only |
| Device tests | acceptance criteria, Pencil latency, memory, thermal | owner's iPad | Not yet possible |

## Running

```sh
# Linux / Docker
docker run --rm -v "$PWD":/src -w /src/Packages/InkCalcKit swift:6.0-noble swift test
docker run --rm -v "$PWD":/src -w /src/Packages/InkCalcKit swift:6.0-noble \
  sh -c 'swift build -c release --product inkeval && .build/release/inkeval synthetic 300 1'

# macOS
cd Packages/InkCalcKit && swift test
xcodegen generate
xcodebuild test -project InkCalc.xcodeproj -scheme InkCalc \
  -destination 'platform=iOS Simulator,name=<an iPad simulator>' CODE_SIGNING_ALLOWED=NO
```

## Latest results

See PROGRESS.md (updated each milestone with the date, environment and numbers).

## Device test checklist (for the owner)

1. Acceptance criteria in ROADMAP.md.
2. Write `12 × 3 =`, `1/2 + 1/3 =` (as a stacked fraction), `2^10 =`, `√16 =`, `x = 5` then `x^2 + 1 =`. Note any wrong recognition and what you wrote.
3. Write fast for a minute: does ink lag? Does the answer appear within about a second of stopping?
4. Open a notebook with 20+ pages, zoom in and out, scroll quickly: any blank tiles or stutter?
5. Rotate the iPad and use Split View: do answers stay next to their expressions?
6. Force-quit while writing, reopen: is the last few seconds of ink kept?
7. Export a page as PDF and open it in Files.

Recorded handwriting from step 2 is the most valuable input for improving recognition (see Documentation/RecognitionDataset.md).

## Performance targets (goals, not measurements)

| Metric | Target on iPad Pro 1st gen |
|---|---|
| Pencil ink latency | PencilKit native (no added work on the touch path) |
| Answer after pen lift | < 600 ms for a single line |
| Scrolling/zoom | 60 fps on a typical page |
| Memory | < 300 MB with a 30-page notebook open |
| Launch to library | < 1.5 s |
