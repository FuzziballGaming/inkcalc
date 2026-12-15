# Working rules for AI-assisted development (InkCalc)

Read this before changing anything.

## Hard constraints
- Minimum deployment target is iOS 16.0. Never raise it. No iOS 17+ API without `#available` and an iOS 16 path.
- Target device: iPad Pro 1st gen (A9X, 2 GB RAM, iPadOS 16.7.2). Keep memory and CPU use modest; no Neural Engine assumptions.
- No private APIs, no network calls, no telemetry, no ads, no accounts. Notes never leave the device unless the user exports them.
- Never commit certificates, passwords, signing identities, private keys, provisioning profiles or API credentials.
- Do not create paid services or spend money (including paid GitHub Actions minutes beyond the free allowance) without the owner's permission.

## Honesty rules
- Never report a synthetic test as a device test. Never fabricate builds, benchmarks, test results or recognition accuracy.
- Never claim a signed IPA exists without credentials and a successful log.
- Do not replace hard features with stubs, hardcode answers, or quietly remove requested features. If something is unfinished, list it in KNOWN_ISSUES.md.
- Do not claim the app is finished until the acceptance criteria in ROADMAP.md are met on a real iPad.

## Layout
- `Packages/InkCalcKit`: MathEngine, InkRecognition, NotebookCore (no UIKit). Unit tests here must pass on Linux.
- `InkCalc/`: the iPad app. UIKit/PencilKit/SwiftUI only here.
- `project.yml`: XcodeGen. Do not commit `InkCalc.xcodeproj`.

## Commands
- Package tests on Linux (Docker): `docker run --rm -v "$PWD":/src -w /src/Packages/InkCalcKit swift:6.0-noble swift test`
- Package tests on macOS: `cd Packages/InkCalcKit && swift test`
- Recognition evaluation: `swift run -c release inkeval synthetic 300 1` (synthetic only) or `inkeval dataset file.json`
- App: `xcodegen generate && xcodebuild -scheme InkCalc -destination 'platform=iOS Simulator,name=iPad Pro (11-inch) (4th generation)' test CODE_SIGNING_ALLOWED=NO`

## Conventions
- Swift 5 language mode. Value types for models; `final class` for services. `@MainActor` on UI-facing classes.
- Every MathEngine behaviour change needs a test. Record semantic choices in DECISIONS.md.
- Update PROGRESS.md, TASKS.md, CHANGELOG.md and KNOWN_ISSUES.md with each milestone.
