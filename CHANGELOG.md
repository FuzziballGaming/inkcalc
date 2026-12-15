# Changelog

## 0.1.0 (unreleased)

### Changed
- Finger drawing now follows the iPad's "Only Draw with Apple Pencil" setting by default, and has its own toolbar button (it was hidden in the Insert menu and fingers could never draw by default). Reported on the first device install.

### Added
- Math engine: exact rational arithmetic with big integers, Pratt parser with implicit multiplication and handwritten-style input, functions, variables, user functions, equation and system solving, statistics, numeric calculus, number formatting.
- Page dependency graph with order-independent definitions, shadowing, cycle detection and incremental recalculation.
- Handwriting recognition: line grouping, symbol segmentation, $P point-cloud classifier with personalization, 2D layout analysis, recognition caching, expression tracking.
- Notebook storage with atomic writes, backups, recovery and `.inkcalc` import/export.
- Graph sampling with discontinuity handling, roots, extrema and intersections.
- iPad app (not yet compiled): library, notebook canvas, toolbar, paper styles, answers, inspectors, graphs, text boxes, shapes, images, page manager, PDF export, handwriting training.
- CI: Linux engine tests, macOS simulator tests and unsigned device build; optional signed release workflow.
- Documentation set.
