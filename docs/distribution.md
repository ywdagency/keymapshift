# GitHub distribution

The repository prepares universal macOS 15+ DMGs with an Applications shortcut, installation notes, bundled dictionary attribution and license texts, and a SHA-256 checksum. Binary artifacts and signing material stay out of Git. The signed, notarized [0.2.1 build 4 release](https://github.com/ywdagency/keymapshift/releases/tag/v0.2.1) was published on 2026-10-22.

## Local packaging check

```sh
./scripts/build-release.sh 0.2.8 11 --preview
```

This builds both arm64 and x86_64, assembles and verifies an ad-hoc signed app, and writes `dist/KeymapShift-0.2.8-macOS-universal-preview.dmg` with its checksum. It does not install, launch, notarize, or upload the app. `PREVIEW.txt` marks the image as unsuitable for public installation. Architecture verification confirms the binary contains both slices; Intel execution requires a separate Intel Mac test.

Verify the assembled preview with:

```sh
python3 scripts/verify-dmg.py dist/KeymapShift-0.2.8-macOS-universal-preview.dmg --version 0.2.8 --build-number 11 --preview
```

The verifier mounts the image read-only and checks its checksum, metadata, source revision, dictionaries, license notices, installation shortcut, and both binary architectures. Distribution mode (without `--preview`) additionally requires Developer ID signing, hardened runtime, timestamps, stapled app/image tickets, and Gatekeeper acceptance. It never installs or launches the app and detaches the image after validation or failure. Use a checkout matching the build's source revision, or pass its checkout path with `--source-dir`.

## Signed release

Keep the release bundle ID `com.dmvishnyak.typeswitch` and Developer ID team `QNXZ898ZAB` unchanged. The release script validates this identity before notarization. Apple Development builds use `com.dmvishnyak.typeswitch.dev`; never install them over a release. [Apple TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) explains how privacy grants use designated requirements and why development and distribution signatures differ.

For a guarded local update after verifying a signed release, quit the installed app and run `python3 scripts/install-app.py .build/KeymapShift.app ~/Applications/KeymapShift.app` (use the directory containing the installed app, with the new filename). The installer refuses ad-hoc or wrong-team release signatures, incompatible designated requirements, and a running target. It recognizes the former TypeSwitch filename in the same directory. It stages and validates the copy before replacement and restores the original if the final move fails. It never resets permissions or migrates preference data. Python is only needed for this developer helper, not for ordinary DMG installation.

Apple requires a Developer ID Application certificate, hardened runtime, and notarization for normal Gatekeeper distribution. See [Apple's distribution requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [custom notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Apple Development and ad-hoc signatures do not satisfy that release path.

With a Developer ID identity in the local keychain and credentials previously stored using `xcrun notarytool store-credentials`, run:

```sh
CODE_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTARYTOOL_PROFILE='typeswitch-notary' \
./scripts/build-release.sh 0.2.8 11
```

The script signs with hardened runtime and a secure timestamp, submits an app ZIP to Apple, staples and validates the app ticket, builds and signs the DMG, submits it, staples and validates its ticket, and checks Gatekeeper acceptance before writing the final DMG and checksum to `dist/`. Ticket retrieval errors during stapling or validation with stapler exit code 68 receive at most three attempts with 5 and 10 second delays. Other ticket errors stop immediately; notarization submissions are not retried automatically. Signature, ticket validation, and Gatekeeper checks remain mandatory. Failed checks stop packaging. Only this mode is suitable for a release asset. Build from the intended clean, reviewed commit; notarization uploads the built app and DMG to Apple and does not send user data.

## GitHub draft workflow

The manually triggered **Prepare signed release** workflow runs tests, builds and notarizes the universal DMG, verifies its contents, and creates a **draft prerelease** with the DMG, checksum, signed appcast, and version-specific notes. It never runs on ordinary pushes and does not publish the draft. Run it on `main` with an unused `X.Y.Z` version and increasing numeric build number. Prepare `docs/releases/X.Y.Z.md` before dispatching. Existing tags and releases are refused by default to avoid attaching a different build to an existing version.

For iteration before publication, explicitly select `update_draft` and increase the build number. This mode requires an existing unpublished draft and refuses any existing Git tag. It repeats those checks after notarization before replacing draft assets and updating the target commit and notes. Published releases cannot be updated through this workflow. Keep downloaded copies of earlier candidates if they are needed for comparison.

Configure the Sparkle update key as described below. Configure repository Actions secrets `MACOS_CERTIFICATE_P12_BASE64` (exported Developer ID Application certificate with its private key, base64 encoded), `MACOS_CERTIFICATE_PASSWORD`, `MACOS_SIGNING_IDENTITY` (full certificate name), `NOTARY_API_KEY_P8` (App Store Connect team API key contents), `NOTARY_API_KEY_ID`, and `NOTARY_API_ISSUER_ID`. Use a team API key authorized for notarization. Never commit credentials. The workflow imports them into a temporary keychain, stores a notarytool profile there, and removes the keychain and key file after the job, including failures.

Before publishing the draft, download the assets through a browser on a clean Mac and verify Gatekeeper, drag-and-drop installation, permission onboarding, and the applicable [compatibility checks](compatibility.md). Test both supported processor architectures before claiming both were observed. Update `docs/installation.md`, README, changelog, and release notes to reflect actual publication and verification. The draft's source archive preserves the exact bundled dictionary data and transformation sources alongside their licenses. Publication is a separate maintainer action.

## Stable in-app updates

The release workflow uses the pinned Sparkle tools to sign the final stapled DMG, generate a one-item appcast and verify both signatures before attaching the assets to the draft. For local packaging, run `python3 scripts/prepare-appcast.py dist/KeymapShift-X.Y.Z-macOS-universal.dmg X.Y.Z BUILD` after DMG verification. The tool uses the local Sparkle Keychain account `keymapshift-release`. In Actions it reads `SPARKLE_PRIVATE_KEY` from the feed-preparation step. The corresponding public key lives in `scripts/lib/sparkle-public-key.txt`. Retain a secure backup of the signing key for future releases.

Use a higher CFBundleVersion for every stable update. Publish the verified draft as a regular release and mark it **Latest**. GitHub then serves its signed `appcast.xml` at the permanent latest-release asset URL. Each feed points to the exact DMG under its version tag. Drafts and prereleases stay outside that channel. Keep the signed appcast attached to every subsequent latest release.

## Observed signing verification

The first signed [GitHub workflow run](https://github.com/ywdagency/keymapshift/actions/runs/38344410461) completed successfully and created the unpublished 0.1.0 build 1 candidate. Apple accepted both the app ZIP and DMG. The initial app submission took about 32 minutes; the image submission then completed in under a minute. Workflow credentials were removed successfully.

On 2026-10-13, the candidate downloaded through the GitHub CLI passed local checksum, app/image signature and ticket validation, Gatekeeper assessment, architecture, metadata, resource, attribution, and installation-shortcut checks. The final [build 2 workflow](https://github.com/ywdagency/keymapshift/actions/runs/38384066006) passed, and its downloaded DMG passed the same reusable verifier before publication. Build 2 refreshes the packaged instructions. These checks did not launch or install the app and do not establish a clean-Mac browser-download result, permission onboarding, Intel execution, or broader editor compatibility.

On 2026-10-22, the [0.2.0 build 3 workflow](https://github.com/ywdagency/keymapshift/actions/runs/39883416623) passed source tests, Developer ID signing, notarization, and package verification. The downloaded DMG also passed the local verifier: checksum, version/build, source commit, resources, license notices, both architecture slices, app/image signatures, stapled tickets, and Gatekeeper. The matching local development build was reinstalled and launched on Apple silicon with both permissions granted and its event tap active. Clean-Mac onboarding, Intel execution, and the broader manual compatibility matrix remain unverified.

On 2026-10-22, the [0.2.1 build 4 workflow](https://github.com/ywdagency/keymapshift/actions/runs/39888423951) passed 210 Swift tests, 15 Python tooling tests, Developer ID signing, app/image notarization, and package verification for source commit `1c84df7ad4f6e17751137b3ab786ac185c19901f`. The downloaded DMG passed the local verifier before publication, including checksum, provenance, version/build, resources, license notices, both architecture slices, app/image signatures and stapled tickets, and Gatekeeper. This verification did not install or launch the release; clean-Mac onboarding, Intel execution, and the detailed manual compatibility matrix remain unverified.

On 2026-11-29, the [KeymapShift 0.2.5 build 8 workflow](https://github.com/ywdagency/keymapshift/actions/runs/46347692420) produced a signed, notarized draft for commit `afb10f0bd31cf24e3ee3f96a39fca0d2db8efdb5`. The downloaded universal DMG passed checksum, contents, signature, ticket, architecture, and Gatekeeper checks. On an Apple silicon Mac the guarded installer replaced TypeSwitch 0.2.4 build 7 in Applications. The new release started with an enabled keyboard event tap and the existing preference values. A second launch kept the original process. KeymapShift Dev also exited when the former TypeSwitch release held the shared lock. Clean-Mac browser installation and Intel execution have not been observed for this build.

The [0.2.8 build 11 workflow](https://github.com/ywdagency/keymapshift/actions/runs/46570018147) produced the first Sparkle-enabled stable release from commit `930430d4d01ebdfee3eb7f8886396233685f57aa`. The downloaded DMG passed Developer ID, notarization ticket, Gatekeeper, architecture, checksum and source verification. Both the appcast and the DMG signatures verified against the release public key. After publication the public latest-release feed, versioned DMG and checksum matched the verified draft assets byte for byte. Verification covered the packaged release and public download channel. Clean-Mac installation and Intel execution were not exercised for this release.
