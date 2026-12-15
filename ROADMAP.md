# Roadmap

Estimates are rough and assume AI-assisted development with CI as the only Apple build environment.

## First-release acceptance criteria (v0.1)

All must be checked **on a real iPad Pro (1st gen) running iPadOS 16.7.2**, by the owner:

- [ ] App installs and launches
- [ ] Create a notebook
- [ ] Write handwritten notes
- [ ] Write an arithmetic expression followed by `=` and see the correct answer
- [ ] Erase part of the expression and see the answer update
- [ ] Save, close and reopen; the notebook is intact
- [ ] Works with Wi-Fi off
- [ ] Export a page as PDF

None is checked yet: the app has not been compiled or installed.

## Milestones

| # | Milestone | Status |
|---|---|---|
| M0 | Planning, architecture, repo, CI | Docs and workflows written; waiting for a GitHub repo to run CI |
| M1 | Math engine phases 1–2 (arithmetic, exact rationals, functions, variables, equations) | Done in package, unit-tested |
| M2 | Recognition v1 ($P + layout + personalization), expression tracking | Done in package; synthetic evaluation only |
| M3 | App v0.1: library, canvas, answers, autosave, PDF export | Code written, **not yet compiled** |
| M4 | First CI build, fix compile errors, simulator tests green, unsigned IPA | Next |
| M5 | Owner installs on iPad, acceptance criteria, performance profiling on A9X | Needs owner + device |
| M6 | Recognition quality: recorded dataset, tuning, answers in the user's own handwriting, Core ML backend evaluation | Planned |
| M7 | Math phase 3–4: units and dimensional analysis, significant figures, matrices, symbolic differentiation, inference statistics (t-tests, confidence intervals) | Planned |
| M8 | School features: formula library, physics/chemistry helpers (molar mass, stoichiometry), notebook-scoped variables UI | Planned |
| M9 | Infinite canvas mode, richer shapes, vector ink in PDF | Planned |

## Feasibility summary

* **Feasible on the target device:** ink capture (PencilKit), on-device recognition with a small classifier, exact math, graphing, PDF export. The A9X is fast enough for `$P` on short lines; on a desktop CPU a line takes a few milliseconds, and the A9X is expected to be several times slower but still within the 350 ms debounce. This must be measured on the device.
* **Main risk:** recognition accuracy on real handwriting without a trained model. Mitigations: personalization (user samples), confirmation UI for low confidence, inspector corrections, math-select to force recognition, and a pluggable backend.
* **Other risks:** compile errors in uncompiled UI code (fixed iteratively in CI), memory on 2 GB with large pages (tiled paper, downscaled images, cached recognition), Xcode/runner changes dropping iOS 16 support (CI pins Xcode 16.x), macOS minute costs on a private repo (see BUILD.md).
