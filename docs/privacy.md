# KeymapShift Privacy Model

KeymapShift is a local-only macOS utility. It exists to detect wrong-layout input, safely rewrite text in supported contexts, and switch the active input source when appropriate.

## Data Handling

KeymapShift does not send text, diagnostics, app context, or permission state over the network. Text correction works offline. In distribution builds, Sparkle checks GitHub Releases for signed updates when requested or when automatic checks are enabled. GitHub and its download CDN receive ordinary HTTPS request metadata, including the IP address and updater user agent. System profiling is disabled. The menu bar controls automatic checks and installation.

App Layouts rules store only the selected application's bundle identifier/display name and input-source identifier/display name in local UserDefaults. While any rule exists, a process-local cache remembers the last input-source identifier for up to 128 app bundle identifiers so returning to another app can restore its layout. The cache contains no text or timestamps, is never logged or persisted, and is cleared on restart or removal of all rules. Window activation detection observes only a configured or remembered frontmost application's window identity, minimized state, and focused-control role/subrole metadata through Accessibility. First visits to untracked apps use only the workspace bundle identity and current input-source ID. It does not read window titles or text. These rules select the future input source without rewriting existing text and do not persist a history of app usage.

Dictionary resources are bundled locally. The frequency lists are generated during development from third-party open word-frequency data and are not fetched by the app at runtime.

Russian inflected forms are checked locally against bundled Hunspell bases, flags, and suffix conditions. This recognition does not query the network, collect words, or change the explicit-confirmation requirement for learned corrections.

When a safe word is missing from the bundled dictionary, KeymapShift checks the mapped target against the installed local macOS spelling dictionary. Only an independently recognized target may be kept in process memory for up to 30 seconds and offered through `Add Last Word to Dictionary…` in the menu. Nothing is learned automatically. If the user confirms the correction, the pair is stored locally in `UserDefaults` and can be reviewed or deleted from `Learned Words…`. Learned words are not written to diagnostics or sent over the network.

The runtime buffer is intentionally narrow. It tracks only the active word or editable fragment needed for correction decisions. The latest verified automatic correction may remain in memory for up to three seconds so immediate Esc can restore it. A successful user-triggered Esc restoration clears that candidate and immediately stores the original spelling and its source layout as a permanent exception in local UserDefaults. Esc is the explicit request to keep that word unchanged; there is no additional prompt. Exceptions are case-sensitive, survive app restarts, can be removed in Settings → Exceptions, and are never logged or sent over the network. Failed, refused, and expired undo attempts save nothing. Ordinary typing does not create exceptions. The undo candidate itself is not persisted or written to diagnostics. Diagnostics are redacted by design and must not include raw typed tokens or replacement text. Local diagnostic events may be written to `~/Library/Application Support/TypeSwitch/diagnostics.log`; those entries contain decision metadata, app/control metadata, and redacted AX capability summaries only. AX tree diagnostics may include role, subrole, settable state, selection availability, child count, and text value length, but not the text value itself.

## Permissions

KeymapShift needs Accessibility to listen to and post keyboard events through its active session `CGEventTap`; no separate Input Monitoring grant is requested. [Apple DTS confirms](https://developer.apple.com/forums/thread/828052) that Accessibility covers both capabilities. The filter handles an unmodified Esc belonging to a recent correction in the same focused field, including repeat and release events. Other keyboard events normally pass through. During a correction, a process-local queue holds at most 128 keyboard events with a 500 ms deadline so continued typing can follow the replacement in order. These events are never persisted or logged, and focus or secure-input changes discard them rather than replaying them into another field. Only marked replacement events are excluded from inference; real typing has no time-based suppression window. Mouse-down and scrolling invalidate the opportunity without collecting pointer coordinates. It needs Accessibility to inspect the focused element and perform AX-first text replacement in supported editable controls.

Ordinary apps do not need to be registered. KeymapShift first attempts AX replacement. If an app exposes an empty or unusable AX text model, a bounded fallback may post local delete and physical keyboard events for exactly the observed dictionary-backed token and delimiter. It does not use the clipboard, screen capture, OCR, network calls, or raw diagnostic logging. It never runs after a secure-input, password, terminal, non-writable-context, or ignored-app refusal.

Accessibility is a user-granted macOS privacy permission. The daily release keeps the stable identifier `com.dmvishnyak.typeswitch` and its Developer ID signing team. Source testing uses the separate `com.dmvishnyak.typeswitch.dev` bundle at `~/Applications/KeymapShift Dev.app`, with independent preferences, permissions, and a `TypeSwitch Dev` application-support directory for redacted diagnostics. Permission checks run locally every three seconds and on activation/wake without prompting, reading typed text, or modifying macOS's privacy database. Only an explicit setup button requests permission. Dragging the app icon from setup help exports only the running application bundle URL to the user-selected destination; it does not read or transfer typed text. A signing-identity migration can require a one-time manual grant repair; the application cannot grant access to itself.

Apple references checked for the current permission/API model:

- `CGEvent.tapCreate`: https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate%28tap%3Aplace%3Aoptions%3Aeventsofinterest%3Acallback%3Auserinfo%3A%29
- `CGEvent.post(tap:)`: https://developer.apple.com/documentation/coregraphics/cgevent/post%28tap%3A%29
- `CGEvent.keyboardSetUnicodeString`: https://developer.apple.com/documentation/coregraphics/cgevent/keyboardsetunicodestring%28stringlength%3Aunicodestring%3A%29
- `AXUIElement`: https://developer.apple.com/documentation/applicationservices/axuielement
- `AXUIElementSetAttributeValue`: https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue
- `NSTextInputContext.keyboardInputSources`: https://developer.apple.com/documentation/appkit/nstextinputcontext/keyboardinputsources
- `Information Property List`: https://developer.apple.com/documentation/bundleresources/information-property-list
- `CFBundleIdentifier`: https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleidentifier

## Refusal Policy

KeymapShift must do nothing when a context is unsafe or ambiguous. V1 refuses password-like fields, secure input, terminal-like contexts, non-writable AX contexts, missing selection ranges, missing observed tokens, and auto-fix tokens missing from the local dictionary. A missing token can become a learning candidate only after the same safety checks pass; it still cannot be rewritten until the user explicitly confirms and types it again.

Unbounded or speculative synthetic delete-and-retype is excluded from v1. The compatibility fallback must remain dictionary-backed, word-boundary-only, frontmost-app-validated, and gated by the same refusal policy. Refusal is preferable to a risky rewrite.

## Internal Test Requirement

Before using KeymapShift as a daily utility, internal testing must confirm that diagnostics remain redacted, blocked contexts refuse cleanly, and dictionary auto-fix remains limited by the global toggle and safety gates.
