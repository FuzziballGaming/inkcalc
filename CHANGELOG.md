# Changelog

## 0.1.0 (unreleased)

### Added
- Browser playground (Playground/): the same recognizer and math engine compiled to WebAssembly with the Swift 6.4.3 SDK, on a drawing page. Built by .github/workflows/playground.yml to the playground-build branch. InkCalcKit now reaches Foundation through a per-module Platform.swift so the WebAssembly build can use FoundationEssentials (14 MB instead of 64 MB).
- Neural handwritten-symbol classifier trained on Google's MathWriting dataset (CC BY-NC-SA 4.0), replacing hand-drawn `$P` prototypes. Expressions read exactly right on held-out real handwriting: 26.5% → 53.1%. Training pipeline in Tools/recognizer-training; `inkeval mathwriting` and `inkeval mwexpr` measure it.
- Share › Export Handwriting Samples: exports the page's strokes with what was recognized and what the user corrected, for measuring and tuning recognition. `inkeval dataset` reads it.

### Changed
- Drawing input is now a setting (Inspector › Input). Default: a finger or passive stylus draws and two fingers scroll. Option: Apple Pencil only. Previously only Apple Pencil could draw unless a hidden menu item was used. Reported on the first device install.

### Added
- Neural handwritten-symbol classifier trained on Google's MathWriting dataset (CC BY-NC-SA 4.0), replacing hand-drawn `$P` prototypes. Expressions read exactly right on held-out real handwriting: 26.5% → 53.1%. Training pipeline in Tools/recognizer-training; `inkeval mathwriting` and `inkeval mwexpr` measure it.
- Math engine: exact rational arithmetic with big integers, Pratt parser with implicit multiplication and handwritten-style input, functions, variables, user functions, equation and system solving, statistics, numeric calculus, number formatting.
- Page dependency graph with order-independent definitions, shadowing, cycle detection and incremental recalculation.
- Handwriting recognition: line grouping, symbol segmentation, $P point-cloud classifier with personalization, 2D layout analysis, recognition caching, expression tracking.
- Notebook storage with atomic writes, backups, recovery and `.inkcalc` import/export.
- Graph sampling with discontinuity handling, roots, extrema and intersections.
- iPad app (not yet compiled): library, notebook canvas, toolbar, paper styles, answers, inspectors, graphs, text boxes, shapes, images, page manager, PDF export, handwriting training.
- CI: Linux engine tests, macOS simulator tests and unsigned device build; optional signed release workflow.
- Documentation set.
