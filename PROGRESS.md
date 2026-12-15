# Progress

Last updated: 2026-12-15

## Verified (with what)

| Item | Evidence |
|---|---|
| Swift package builds and all 61 unit tests pass | `swift test` in the `swift:6.0-noble` Docker image (Swift 6.0 toolchain, Swift 5 language mode), x86-64 Linux. Not yet run on macOS. |
| All required math cases from the spec | `RequiredCasesTests` (part of the 61) |
| Recognizer, synthetic ink | `inkeval synthetic 300 <distortion>`, release build, x86-64 Linux container. **Synthetic ink only. Not real handwriting, not an iPad.** |

Synthetic recognizer results (300 isolated symbols, 300 short expressions, seeded):

| Distortion | Symbols correct | Expressions correct |
|---|---|---|
| 0.5 | 300/300 | 299/300 |
| 1.0 | 300/300 | 294/300 |
| 1.5 | 297/300 | 227/300 |
| 2.0 | 278/300 | 99/300 |

Median latency per expression at distortion 1.0 was about 6 ms on the container's CPU. The A9X will be slower; this has not been measured.

## Written but not verified
- The entire iPad app (`InkCalc/`) and its integration tests. Not compiled yet: needs the CI macOS runner.
- CI and signed-release workflows. Not run yet: no GitHub repository attached.

## Not started
See TASKS.md items marked ○ and KNOWN_ISSUES.md.

## Acceptance criteria
0 of 8 verified (see ROADMAP.md). They require the app to be built and installed on the iPad.

## Development notes
- All work so far was done directly by a single Claude Opus 5.5 session; no subagents or other models were used.
- No GitHub Actions minutes have been used and nothing has been purchased.
