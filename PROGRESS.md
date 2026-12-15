# Progress

Last updated: 2026-12-15 (CI run 49466760951, commit e838da5)

## Verified (with what)

| Item | Evidence |
|---|---|
| Swift package builds and all 61 unit tests pass | Linux (`swift:6.0-noble`) and macOS 15 arm64 runner with Xcode 16.4, in GitHub Actions |
| iPad app compiles; 5 app integration tests pass | Xcode 16.4, latest iPad simulator on the `macos-15-arm64` runner (a newer iOS than 16; iOS 16 simulator not tested) |
| Unsigned Release device build | arm64, `MinimumOSVersion` 16.0, `minos 16.0` (verify-device-build.sh), packaged as `InkCalc-3-UNSIGNED.ipa` |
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

## Recognition on real handwriting (2026-12-15)

Measured with `inkeval` on Google's MathWriting dataset (real handwriting; x86 Linux, not an iPad):

| | Before (hand-drawn `$P` prototypes) | After (neural classifier) |
|---|---|---|
| Single symbols, writers not in training | 52.9% | 87.8% |
| Flat expressions, `test` split (49) | 26.5% | 53.1% |
| Flat expressions, `valid` split (61, used for tuning) | 24.6% | 55.7% |

Median recognition time per expression on the container CPU: about 8 ms. Not yet measured on the A9X. Not yet measured on the owner's handwriting.

## Written but not verified
- The app's UI behaviour beyond the integration tests (drawing, toolbar, inspectors, graphs, library). Nothing has been exercised by hand.
- Anything on a real iPad or on iPadOS 16.
- The signed-release workflow (needs the owner's Apple credentials).

## Not started
See TASKS.md items marked ○ and KNOWN_ISSUES.md.

## Acceptance criteria
0 of 8 verified (see ROADMAP.md). The app now builds; the criteria need it installed on the iPad.

## Development notes
- All work so far was done directly by a single Claude Opus 5.5 session; no subagents or other models were used.
- CI runs on a public repository, where standard runners are free. Nothing has been purchased.
