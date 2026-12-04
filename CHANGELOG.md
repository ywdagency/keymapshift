# Changelog

## KeymapShift 0.2.10

Build 13 brings Settings to the front on the first selection from the menu bar. General fits without vertical scrolling, and the keyboard layout controls are in the Languages pane.

## KeymapShift 0.2.8

Build 11 adds signed in-app updates from GitHub Releases. Users can enable hourly background checks and installation on quit, or update immediately from the menu bar. Install 0.2.8 manually when upgrading from an earlier version.

## KeymapShift 0.2.7

Build 10 fixes wrong-layout correction in the Slack desktop composer and macOS Messages. Slack verifies the word and delimiter at the caret before replacement. Messages selects the matching text and replaces it in one input, including when it capitalizes the first letter of a draft. Both paths were exercised in real unsent drafts.

## KeymapShift 0.2.6 candidate

KeymapShift 0.2.6 (build 9) corrects trailing punctuation with a wrong-layout word. Typing `руддщ,` on the Russian layout produces `hello?`. Immediate Esc restores the original punctuation and word.

## KeymapShift 0.2.5 candidate

KeymapShift 0.2.5 (build 8) renames TypeSwitch. Existing release and development installations retain their respective preferences, dictionaries, exceptions, and signing identities. The installer recognizes both bundle filenames.

## TypeSwitch 0.2.4 candidate

Preparing 0.2.4 build 7 with a compact permission window and one primary action. The 0.2.2 build 5 candidate was signed, notarized, verified, and installed locally; the public download remains 0.2.1.

- Add a native visual permission guide, live setup status, and a draggable application fallback. Require Accessibility alone, which covers both event listening and posting; keep event-tap confirmation mandatory.
- Isolate TypeSwitch Dev's signing identity, preferences, and diagnostics from the daily release while preventing both rewriters from running together.
- Refuse incompatible, ad-hoc, wrong-team, or running-app replacements through the guarded installer. Validate release signing identity before notarization.
- Check permissions without prompting in the background and after wake. Report monitoring as active only after event-tap confirmation, retry failures with a delay, and reject stale callbacks.
- Explain the one-time repair for grants tied to the former development signature. Normal updates must retain the release's signing requirement.

Verification: 217 Swift tests pass in the serial local run and 27 Python tooling tests pass. The prior candidate passed Developer ID signing, notarization, Gatekeeper, universal package and guarded installation checks. Missing-access, ready and monitoring-failure setup states were rendered in light/dark previews. Actual TCC retention and the real-app compatibility matrix remain manual checks.

## 0.2.1 — 2026-10-22

Published build 4 as a signed, notarized universal release with session input-source restoration alongside explicit application layout rules. See [release notes and downloads](https://github.com/ywdagency/keymapshift/releases/tag/v0.2.1).

### Added

- Restore an unconfigured application's last input source when returning from an app such as Resolve. Explicit App Layouts rules take priority, manual language changes remain possible, and the bounded source cache stays in process memory only while at least one rule exists.

### Verification

- All 210 Swift tests and 15 Python tooling tests pass. The downloaded DMG passed checksum, source-revision, metadata, resource, license, architecture, signature, ticket, and Gatekeeper checks. The owner reports that the current app behaves as expected; detailed real-app compatibility checks and Intel execution remain unverified.

## 0.2.0 — 2026-10-22

Published build 3 as a signed, notarized universal prerelease with application layout rules and the Accessibility discovery stall fix. See [release notes and downloads](https://github.com/ywdagency/keymapshift/releases/tag/v0.2.0).

### Added

- App Layouts settings associate applications with exact enabled input sources. Rules run on window activation, preserve subsequent manual language changes until the next activation, and skip secure/password and terminal contexts. Settings remain local and independent of Ignored Apps.

### Fixed

- Inspect only the focused control during input instead of searching descendants, including when the focused field is empty. Limit each Accessibility request to 20 ms and share a 40 ms inspection deadline; discard incomplete snapshots and back off unresponsive applications for 500 ms.
- Bound pending input to 128 events. Sequence gaps, excessive backlog, and failed context inspection discard the interrupted token through the next delimiter, preventing a partial token from becoming a rewrite candidate.

### Verification

- All 200 Swift tests pass, including focused regression coverage for AX deadlines, empty fields, incomplete safety metadata, application rules, and input continuity. Broader real-app typing and window-notification compatibility remain unverified.

## 0.1.0 — 2026-10-13

Published the first signed, notarized universal macOS DMG as an experimental prerelease (build 2). See [release notes and downloads](https://github.com/ywdagency/keymapshift/releases/tag/v0.1.0).

### Fixed

- Retry Apple ticket retrieval at most three times after stapler error 68, including transient CloudKit connection failures, while retaining all signature, ticket validation, and Gatekeeper checks. Invalid or revoked ticket errors fail immediately.

- Recognize `what's` in the bundled English dictionary so `црфеэы` corrects at a word boundary, including title case and trailing punctuation.

- Serialize text replacement and layout switching with a bounded input queue; replay continued typing in order with the refreshed layout. Remove the 250 ms real-input suppression window and recheck freshness atomically before capture. Regression tests cover typing during fallback deletion/insertion, modifiers, queue limits, cancellation, and undo key releases; the user reported one missing contraction in a Codex fast-typing sample, with broader real-app verification still pending.

- Set explicit modifiers and Unicode characters on bounded fallback keyboard events to preserve replacement case. The user confirmed `lfkmit` → `дальше` in Codex after the fix; broader manual verification remains incomplete.

### Changed

- Verify release DMG contents, source revision, resources, license notices, signatures, and notarization before uploading assets. CI also builds and checks an ad-hoc universal image. Allow explicit updates of unpublished draft candidates while refusing existing tags and published releases; refresh installation instructions for signed builds.

- Prepare universal macOS DMGs with bundled license notices, checksums, installation instructions, and a manually triggered GitHub draft release workflow requiring Developer ID signing and notarization. Local preview packaging is available without release credentials.

- Replace immediate Backspace undo with Esc, preserving the delimiter and restoring the source layout. Continued input and context changes cancel the opportunity.
- Save a permanent, case-sensitive layout exception immediately after a successful Esc undo, without an additional prompt; manage exceptions in Settings → Exceptions.
- Use one curated dictionary for source-language uppercase abbreviation protection and wrong-layout recognition, including `USB`, `SD`, and `SDI`, while retaining normal correction for uppercase words and refusing competing targets or valid source words.

- Recognize Russian inflected forms using bundled Hunspell suffix rules and flagged bases, including `rjgbhjdfybtv` → `копированием`, while protecting valid English and ambiguous Russian/Ukrainian candidates.
- Separate Input Monitoring and Accessibility setup actions request the selected permission and open its matching System Settings pane.
- Input Monitoring setup explicitly registers the access request through `IOHIDRequestAccess`.
- Settings can reveal the running app in Finder for manual addition to macOS permission lists.
- Returning to TypeSwitch refreshes permission state and starts monitoring after access is confirmed. Detected permission revocation clears pending input state and stops monitoring.
- Removed dictionary coverage counts from Settings → About; source and license attribution remains available.
- Added contributor guidance and issue templates, and extended macOS CI to build release executables.

## Initial public source snapshot — 2026-10-12

Published the experimental Swift 6 implementation, local EN/RU/UA dictionaries, controlled test host, and automated tests with a reviewed public history. See the [publication review](docs/publication-review.md). No notarized binary release was published.
