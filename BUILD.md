# Building, signing and installing

There is no Mac in this project's setup. All Apple builds run on GitHub Actions macOS runners.

## Build types (never confuse these)

| Build | Where | Installable on iPad? | Produced by |
|---|---|---|---|
| Package tests | Linux container or macOS | n/a | `swift test` |
| Simulator build + app tests | macOS runner | No (simulator only) | `CI` workflow |
| **Unsigned** device build (`InkCalc-N-UNSIGNED.ipa`) | macOS runner | **Not directly.** Must be signed first (see below) | `CI` workflow |
| **Signed** ad-hoc / App Store build | macOS runner | Yes, if signed with credentials that include your iPad | `Release (signed)` workflow, only when signing secrets exist |

The CI log says which one it produced. A signed IPA exists only if the `Release (signed)` workflow ran successfully with your credentials.

## What CI does

`.github/workflows/ci.yml` runs on every push to `main`, every pull request, and on demand:

1. **Engine tests (Linux):** `swift test` for `Packages/InkCalcKit`, then the synthetic recognizer evaluation. Linux minutes are cheap.
2. **App (macOS 15 runner):** selects Xcode 16.x (override with the `XCODE_VERSION` env var), installs XcodeGen, generates the project, runs app tests in an iPad simulator, builds an unsigned Release app for `generic/platform=iOS`, verifies it is arm64 with `MinimumOSVersion` 16.0, and uploads `InkCalc-N-UNSIGNED.ipa` (kept 14 days) and logs.

The macOS job only starts if the Linux job passes, so a broken engine never spends macOS minutes.

## Costs (checked December 2026; check GitHub's current pricing page before relying on it)

* **Public repository:** standard GitHub-hosted runners are free.
* **Private repository on GitHub Free:** the monthly free allowance covers roughly 190 macOS minutes (macOS minutes cost about 10× Linux minutes). One CI run is expected to take about 10–20 macOS minutes, so roughly 10–15 runs a month. This is an estimate, not a measurement; the first real runs will tell.
* With the default spending limit of $0, GitHub stops jobs when the allowance runs out instead of charging. **Do not raise the spending limit without deciding to pay.** This project will never change it for you.
* To save minutes: documentation-only pushes skip CI; superseded runs are cancelled; you can run CI manually (`workflow_dispatch`) instead of on every push by editing the `on:` block.

## Commands from Windows (PowerShell)

```powershell
# First time: clone and push
git clone https://github.com/<owner>/<repo>.git
cd <repo>

# Run CI manually and watch it (GitHub CLI: winget install GitHub.cli)
gh workflow run CI
gh run watch

# Download the unsigned IPA from the latest successful run
$run = gh run list --workflow CI --status success --limit 1 --json databaseId --jq ".[0].databaseId"
gh run download $run --pattern "InkCalc-*-UNSIGNED" --dir .\artifacts

# Package tests locally with Docker Desktop (optional)
docker run --rm -v "${PWD}:/src" -w /src/Packages/InkCalcKit swift:6.0-noble swift test
```

## Getting it onto the iPad

An iPad only runs apps signed with a certificate it trusts. Options, cheapest first:

1. **Free Apple ID + a Windows sideloading tool** (for example Sideloadly, or AltStore with AltServer for Windows). These re-sign the unsigned IPA with your own free Apple ID. The app expires after 7 days and must be re-signed; free accounts are limited to 3 sideloaded apps. On Windows, Sideloadly needs Apple's iTunes from apple.com (not the Microsoft Store version). On the iPad, turn on Settings › Privacy & Security › Developer Mode, then trust your Apple ID under Settings › General › VPN & Device Management. These are third-party tools not made by this project; review them yourself before giving them your Apple ID. Cost: free.
2. **Apple Developer Program** (paid, annual fee, your decision). Enables the `Release (signed)` workflow:
   * **Ad hoc:** register your iPad's UDID in the developer portal, create an Ad Hoc distribution certificate and profile, and install the resulting IPA through Apple Configurator, Finder on any Mac, or a sideloading tool. Valid for a year.
   * **TestFlight:** upload to App Store Connect and install with the TestFlight app. Check that the TestFlight app version available for iPadOS 16.7.2 can still install builds before relying on this.

## Signed release workflow (optional, needs your credentials)

`.github/workflows/release-signed.yml` runs only when started by hand. It stops immediately with an error if these repository secrets are missing (Settings → Secrets and variables → Actions):

| Secret | What |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | Your distribution certificate exported as .p12, base64-encoded |
| `P12_PASSWORD` | Password of that .p12 |
| `BUILD_PROVISION_PROFILE_BASE64` | Matching provisioning profile, base64-encoded |
| `APPLE_TEAM_ID` | Your team ID |
| `KEYCHAIN_PASSWORD` | Any random string |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | Only for TestFlight upload |

Base64-encode a file in PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("cert.p12")) | Set-Clipboard`

The workflow uses a temporary keychain and deletes it at the end. Never commit any of these files; `.gitignore` blocks the common extensions.

## SHA-256 repository

The GitHub repository uses SHA-256 object IDs. `actions/checkout@v4` cannot fetch those, so the workflows check out with plain git (`Scripts/ci-checkout.sh` holds the same commands). Local clones work normally with Git 2.29 or newer.

## Xcode version notes

The project builds with Swift 5 language mode and `IPHONEOS_DEPLOYMENT_TARGET = 16.0`. Xcode 16 and newer can target iOS 16. The CI script prefers the newest Xcode 16.x on the runner image so that results are reproducible; set `XCODE_VERSION` to use another one (App Store uploads may require a newer SDK).
