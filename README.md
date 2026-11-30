# TypeSwitch

[![Swift verification](https://github.com/ywdagency/typeswitch/actions/workflows/ci.yml/badge.svg)](https://github.com/ywdagency/typeswitch/actions/workflows/ci.yml)

A native macOS menu bar utility that corrects words typed with the wrong keyboard layout. Built with Swift 6, SwiftUI, AppKit, CoreGraphics, and Accessibility APIs, with all text processing on the Mac.

> [!WARNING]
> Automated tests cover the core logic and simulated text controls; the manual cross-app compatibility matrix is incomplete. Do not rely on it for important text. Version 0.2.1 is available as a signed, notarized release.

Source candidate **0.2.3 (build 6)** adds a visual setup guide requiring only Accessibility, alongside stable signing and permission recovery. It has not been published; the current download remains 0.2.1. See [candidate release notes](docs/releases/0.2.3.md).

## Installation

**[Download TypeSwitch 0.2.1 for macOS](https://github.com/ywdagency/typeswitch/releases/download/v0.2.1/TypeSwitch-0.2.1-macOS-universal.dmg)** — universal app for Apple silicon and Intel Macs running macOS 15 or newer. No Xcode or Python is needed to run it.

Open the DMG, drag TypeSwitch into Applications, then open the installed app and grant Input Monitoring and Accessibility through Settings → General. The app is signed with Developer ID, notarized by Apple, and passed Gatekeeper checks. See [release notes](https://github.com/ywdagency/typeswitch/releases/tag/v0.2.1), the [SHA-256 checksum](https://github.com/ywdagency/typeswitch/releases/download/v0.2.1/TypeSwitch-0.2.1-macOS-universal.dmg.sha256), and [installation instructions](docs/installation.md). The [distribution guide](docs/distribution.md) covers building release packages.

## What it does

When a dictionary-backed word such as `ghbdtn` is typed with the US English layout, TypeSwitch can replace it with `привет` and switch the input source. It supports English, Russian, and Ukrainian layouts, refuses ambiguous candidates, and lets the user pause correction or ignore individual apps.

Russian recognition includes inflected forms validated by bundled Hunspell rules, such as `rjgbhjdfybtv` → `копированием`, even when that form is absent from the flat word list.

The menu bar app includes language settings, a configurable pause/resume shortcut, local learned corrections, and immediate Esc undo for the most recent correction. Esc restores the original word and input source while preserving the delimiter. A successful Esc undo immediately saves a permanent exception for that exact spelling in its original layout, without an additional prompt. Exceptions stay on this Mac and can be removed in Settings → Exceptions.

Settings → App Layouts associates an application with an enabled macOS input source. Use + to choose an app, then select its layout. The rule runs when an app window becomes active, including returning to an already-running app or opening another window. Background launches do not trigger it. You can change the language manually afterward; it is selected again only on the next window activation. Rules remain local, require Accessibility for window detection, and skip secure/password and terminal contexts. Ignored Apps continues to control text correction independently. If a configured source is unavailable, TypeSwitch keeps the current source instead of substituting another layout.

While App Layouts has at least one rule, TypeSwitch also remembers the last input source used in other applications during the current session. Returning from Resolve to an editor where Russian was selected restores Russian. An explicit app rule takes priority over this session memory. Manual language changes update the remembered source; nothing is restored on duplicate focus notifications. Session memory is cleared on restart or when the last rule is removed. Unavailable remembered sources and unsafe contexts leave the current layout unchanged.

One curated dictionary protects known uppercase abbreviations in their source language and recognizes them on the wrong layout. For example, Russian `ГЫИ`, `ЫВ`, and `ЫВШ` become `USB`, `SD`, and `SDI`; Ukrainian `ГІИ`, `ІВ`, and `ІВШ` produce the same results. Recognition requires uppercase input consistent with the reported source layout, a valid abbreviation target, and no competing dictionary target or valid source word. Capitalization alone does not prevent correction: `LFKMIT` still becomes `ДАЛЬШЕ`. Unlisted abbreviations can be added as local exceptions, which match both the layout and letter case.

## Engineering focus

The implementation separates keyboard-event delivery, physical layout mapping, dictionary inference, context safety, and text replacement. A monotonic input sequence prevents delayed corrections from acting on stale typing. Rewrites must pass checks for secure input, password fields, terminal contexts, writable controls, and a known target token.

Accessibility is the primary replacement path. Some browser controls expose misleading Accessibility text models, so the current implementation also contains a bounded physical-key fallback after context checks. That fallback and real-app compatibility remain an explicit part of the experimental boundary.

```mermaid
flowchart LR
    Input[Keyboard events] --> Buffer[Current-word buffer]
    Buffer --> Inference[Layout mapping and dictionary inference]
    Inference --> Safety[Context safety checks]
    Safety --> Rewrite[AX rewrite or bounded fallback]
    Rewrite --> Verify[Verification and input-source switch]
```

Read the [architecture](docs/architecture.md), [privacy model](docs/privacy.md), and [observed compatibility status](docs/compatibility.md). The repository includes a separate native test host with editable, secure, and read-only controls.

## Build and test

Requires macOS 15 or newer and a Swift 6 toolchain with macOS SDK support, such as Xcode command line tools. There are no third-party Swift package dependencies or API keys to configure.

```sh
git clone https://github.com/ywdagency/typeswitch.git
cd typeswitch
swift build
swift test
python3 -m unittest discover -s scripts/tests
```

Local verification passed 210 Swift tests and 15 Python tooling tests (3 dictionary-generator and 12 packaging checks) on 2026-10-22. Test success does not establish cross-app compatibility; the [manual matrix](docs/compatibility.md) records that separately. GitHub Actions checks builds, tests, and a universal preview DMG on macOS for pushes and pull requests. Python 3 is needed only for development and release tooling; the app has no Python runtime dependency.

For a locally built app bundle that macOS can list in Privacy & Security:

```sh
./scripts/build-dev-app.sh
open ~/Applications/TypeSwitch\ Dev.app
```

The script installs a separate **TypeSwitch Dev** app to `~/Applications/TypeSwitch Dev.app`, with bundle ID `com.dmvishnyak.typeswitch.dev`. It requires a stable signing certificate and refuses ad-hoc installation, because ad-hoc privacy grants can be invalidated whenever code changes. Development builds have separate preferences and permissions and cannot overwrite the daily release. Only one channel may run at a time. The script does not notarize or upload the app.

For the source candidate, grant Accessibility only if you intend to test the utility. A visual Permission Setup window opens at first launch without access and can be reopened from Settings → General. Its main button requests access and opens the matching macOS pane; a clearly labeled illustration shows the switch. If TypeSwitch is absent, drag the app chip into the list or reveal that app in Finder from the chip's context menu. Accessibility covers the app's event listening and posting, so a separate Input Monitoring grant is unnecessary. Nonprompting permission checks run at startup, every three seconds, on application activation, and after wake. The menu reports missing access or failed monitoring instead of a working switcher. `Control+Option+Space` is the default pause/resume shortcut. See [testing](docs/testing.md) for the controlled test host and refusal checks.

## Privacy and limitations

The app has no network client, telemetry, cloud account, or runtime dictionary download. It keeps a short current-word buffer in memory. Confirmed learned words, exceptions, and settings stay in local UserDefaults; optional local diagnostics contain redacted decision and control metadata. The dictionary regeneration script downloads public upstream data only when a developer explicitly runs it.

The project does not claim universal editor support. Secure fields, terminal-like contexts, ignored apps, stale input, and ambiguous words are refused. Manual testing of permission behavior, browser fields, and caret preservation is still in progress. See [security reporting](SECURITY.md) for reporting a possible data exposure.

## Contributing and reporting issues

See [CONTRIBUTING.md](CONTRIBUTING.md) for development checks, dictionary changes, and compatibility reports. Use the [issue templates](https://github.com/ywdagency/typeswitch/issues/new/choose) with synthetic example text. Report possible privacy or security defects through [private vulnerability reporting](https://github.com/ywdagency/typeswitch/security/advisories/new), following [SECURITY.md](SECURITY.md). Recent changes are recorded in the [changelog](CHANGELOG.md).

## Author and licensing

Created by Dmitry Vyshniak. TypeSwitch source code is under the [MIT License](LICENSE). Bundled dictionary data has separate upstream terms, including CC BY-SA 4.0 and GPL-3.0 for Ukrainian Hunspell material. The MIT License does not relicense those data files. Complete copied notices, source links, and transformation details are in [third-party notices](docs/third-party-notices.md) and [LICENSES](LICENSES/).
