# Tasks

Status: ✓ done · ◐ written, not yet verified · ○ to do

## M0 Planning and infrastructure
- ✓ T-001 Architecture, decisions, roadmap, build and test docs
- ✓ T-002 Swift package skeleton (MathEngine, InkRecognition, NotebookCore, inkeval)
- ✓ T-003 XcodeGen project spec, icon, bundled font
- ✓ T-004 CI workflow (Linux engine tests → macOS simulator tests, unsigned device build, IPA artifact)
- ◐ T-005 Signed release workflow (manual, needs owner secrets)
- ✓ T-006 GitHub repository (FuzziballGaming/inkcalc) and first green CI run

## M1 Math engine
- ✓ T-010 BigInt, Rational, Number (exact/real/complex)
- ✓ T-011 Lexer and Pratt parser (implicit multiplication, postfix ops, subscripts, function powers)
- ✓ T-012 Evaluator with limits on steps, depth and size
- ✓ T-013 Builtins: trig (exact special angles), logs, roots, rounding, combinatorics, gcd/lcm, vectors
- ✓ T-014 Solver: linear, quadratic exact, polynomial, numeric, linear systems
- ✓ T-015 Statistics: mean, median, mode, quartiles, sd/variance, regression
- ✓ T-016 Numeric derivative and adaptive integration
- ✓ T-017 Formatter (fractions, significant digits, scientific)
- ✓ T-018 MathSheet dependency graph, shadowing, cycles, incremental recalculation
- ○ T-019 Units and dimensional analysis
- ○ T-020 Significant-figure mode
- ○ T-021 Matrices
- ○ T-022 Symbolic differentiation and simplification
- ○ T-023 Inference statistics (t-tests, confidence intervals, distributions)

## M2 Recognition
- ✓ T-030 Stroke model, line grouping, segmentation
- ✓ T-031 $P classifier with built-in prototypes and user samples
- ✓ T-032 Layout analysis (fractions, exponents, radicals, `=`, `÷`, dots, x vs ×)
- ✓ T-033 Recognition cache, `=`-line screening, selection recognition
- ✓ T-034 Expression tracking with stable identity
- ✓ T-035 Synthetic evaluation harness (`inkeval`)
- ○ T-040 Recorded real-handwriting dataset (needs the owner's writing)
- ○ T-041 Tune thresholds on real data; measure on A9X
- ◐ T-042 In-app export of handwriting samples (Share › Export Handwriting Samples)
- ○ T-043 Core ML backend evaluation
- ○ T-044 Wider symbol set (more letters, Greek, `<`, `≤`, `∫`, `Σ`)

## M3 App
- ◐ T-050 Library: notebooks, folders, favorites, recents, search, rename/duplicate/delete, thumbnails
- ◐ T-051 Import/export `.inkcalc` archives
- ◐ T-052 Canvas: PencilKit tools, eraser modes, lasso, colors, widths, undo/redo, Pencil-only toggle
- ◐ T-053 Paper styles (blank, ruled, grid, engineering, dot, dark, custom spacing) on a tiled layer
- ◐ T-054 Shapes with straight-line assistance, text boxes, images
- ◐ T-055 Answers in handwriting font, stable under zoom/scroll, inspect/copy/move/hide/convert
- ◐ T-056 Answer inspector: corrections, confirm, alternatives, Solve, Graph
- ◐ T-057 Calculation inspector: variables, angle unit, format, scope, auto-calculate
- ◐ T-058 Graphs: adaptive sampling, discontinuities, roots/extrema/intersections, sliders, trace
- ◐ T-059 Page manager: reorder, duplicate, delete
- ◐ T-060 Autosave, crash recovery from backups
- ◐ T-061 PDF export
- ◐ T-062 Handwriting training (personalization)
- ○ T-063 Notebook-scoped variables wired into the page calculator
- ○ T-064 Infinite canvas mode
- ○ T-065 Answers in the user's own handwriting

## M4–M5 Verification
- ✓ T-070 Fix compile errors from the first CI run
- ✓ T-071 Simulator integration tests green
- ○ T-072 Owner installs on iPad; acceptance criteria
- ○ T-073 Instruments profiling (memory, CPU, frame rate) on A9X
