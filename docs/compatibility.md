# KeymapShift Compatibility Matrix

This matrix records observed behavior during internal testing. Do not trust app-specific auto-fix behavior based on assumptions; update this file from real test results.

Statuses:

- `untested`: no result yet.
- `supported`: dictionary auto-fix works and refusal behavior is understood.
- `partial`: some flows work, but auto-fix or selection behavior is not safe enough.
- `blocked`: KeymapShift intentionally refuses.
- `unsafe`: risky behavior observed; do not continue compatibility widening until fixed.

## Expected Classification

| Context | Expected v1 classification | Notes |
| --- | --- | --- |
| Controlled host AppKit editable controls | supported | First required rewrite gate before third-party apps. |
| Controlled host SwiftUI editable controls | supported | First required SwiftUI range-behavior gate. |
| Controlled host secure field | blocked | Must refuse without rewrite or layout switch. |
| Controlled host read-only field | blocked | Must refuse without fallback. |
| Native AppKit text field | supported | Primary controlled host for first test. |
| SwiftUI text field | supported | Verify AX range behavior before trusting auto-fix. |
| Safari textarea | partial | Manual first; auto-fix only if AX behavior is stable. |
| Safari web input | partial | Manual first; auto-fix only if AX behavior is stable. |
| Chrome textarea | partial | Manual first; auto-fix only if AX behavior is stable. |
| Chrome web input | partial | Manual first; auto-fix only if AX behavior is stable. |
| Notes | untested | Classify before trusting auto-fix. |
| Mail compose | untested | Classify before trusting auto-fix. |
| Slack desktop composer (plain `AXTextArea`) | partial | On 2026-11-30, the installed KeymapShift Dev corrected `ghbdtn ` to `привет ` in a real unsent Slack draft, both in an empty composer and between two words. The caret followed the space, neighboring text stayed intact, and the input source switched to Russian. |
| Messages composer (`messageBodyField`) | partial | KeymapShift selects the verified word and delimiter and replaces them with one Unicode input. In a live unsent draft on 2026-11-30, typing `ghbdtn ` produced `привет ` (allowing initial capitalization) and switched the input source while preserving neighboring text. Interrupted or unavailable focus inspections can still skip a word. Esc undo has automated coverage. |
| ChatGPT desktop composer (`com.openai.codex` / `com.openai.chat`) | partial | `AXTextArea` is inspection-only; use the bounded fallback without an AX text mutation, then confirm replacement and input-source switch. Other control roles remain AX-first. |
| Chrome/WebView empty AX input | partial | AX-first; bounded fallback is expected after a recoverable text-model failure. |
| Telegram | untested | Ignore the app if compatibility testing finds risky behavior. |
| Terminal | blocked | Must refuse. |
| iTerm2 | blocked | Must refuse. |
| Password field | blocked | Must refuse. |
| Secure input enabled context | blocked | Must refuse. |
| SSH/sudo-like context | blocked | Must refuse or remain unsupported. |

## Internal Test Results

Application layout rules have automated coverage for window-transition deduplication, background/no-window refusal, manual language override, source availability, persistence, and removal. Actual window notification delivery in DaVinci Resolve remains untested. Manual verification must cover returning to an already-running Resolve window, opening/restoring a window, a background launch without an active window, and manually changing the language until the next window transition. These checks concern input-source selection; they do not establish text-rewrite compatibility.

Session source restoration has automated coverage for editor (Russian) → Resolve (English rule) → editor (Russian), manual changes in either app, delayed source notifications, no-window transitions, sensitive-context refusal, unavailable sources, baseline refresh, and cache clearing/bounds. The corresponding real-app round trip remains untested. Also verify that manual source changes in an unconfigured app survive switching between its windows, while Resolve's explicit rule runs again on its next window activation.

| App | Control | Flow | Expected | Actual | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| KeymapShift Test Host | AppKit `NSTextField` | Dictionary auto-fix | Rewrite `ghbdtn ` to `привет ` | Not run | untested | First controlled single-line target. |
| KeymapShift Test Host | AppKit `NSTextView` | Dictionary auto-fix | Rewrite `ghbdtn ` to `привет ` | Not run | untested | First controlled multiline target. |
| KeymapShift Test Host | SwiftUI `TextField` | Dictionary auto-fix | Rewrite `ghbdtn ` to `привет ` | Not run | untested | Confirm caret remains after delimiter. |
| KeymapShift Test Host | SwiftUI `TextEditor` | Dictionary auto-fix | Rewrite `ghbdtn ` to `привет ` | Not run | untested | Confirm caret remains after delimiter. |
| KeymapShift Test Host | SwiftUI `SecureField` | Dictionary auto-fix | Refuse | Not run | untested | Must not rewrite or switch future layout. |
| KeymapShift Test Host | Read-only `NSTextField` | Dictionary auto-fix | Refuse | Not run | untested | Must not invoke bounded fallback. |
| TextEdit | Plain text document | Dictionary auto-fix | Rewrite a known wrong-layout word at boundary | Not run | untested | First controlled native target. |
| Safari | Textarea | Dictionary auto-fix | Rewrite through AX or bounded fallback | Not run | untested | Ignore the app immediately if risky behavior appears. |
| Chrome | Textarea | Dictionary auto-fix | AX safety inspection followed directly by bounded fallback; caret remains after delimiter | Awaiting retest after direct-fallback fix | untested | Chrome's writable `AXSelectedText` produced an inconsistent post-write model, so every AX text mutation is forbidden. |
| ChatGPT desktop app | `AXTextArea` composer | Dictionary auto-fix | Rewrite `ghbdtn ` to `привет ` through bounded fallback without AX mutation | Not run | untested | Confirm exact replacement and target input source. |
| Codex desktop app (`com.openai.codex`) | Composer with empty `AXGroup` text model | Dictionary auto-fix through bounded fallback | Rewrite `lfkmit ` to `дальше ` | User confirmed `дальше` on 2026-10-12 after the event fix; previously reported `ДАЛЬШЕ` and `ДаЛьшЕ` | partial | Events now carry explicit flags and Unicode payload. Lowercase replacement was manually confirmed; title/uppercase delivery and the wider compatibility matrix remain unverified. |
| Codex desktop app (`com.openai.codex`) | Composer | Esc undo and permanent exception | Restore original word/layout, retain delimiter, save the exact spelling/layout immediately without a prompt | User confirmed Esc restored the word on 2026-10-12 in the previous confirmation-based build; immediate exception saving awaits manual retest | partial | Automated tests cover successful undo persistence, refused undo without persistence, removal, filtering, expiry, and case/layout matching. Exact delimiter/caret preservation, normal Backspace, and refusal cases still need manual verification. |
| KeymapShift Test Host | Editable controls | Continuous typing during replacement and Esc undo | Preserve following keys in order and case after replacement | Not run | untested | Automated tap/text-control simulations cover fast input, queue limits, cancellation, and replay; controlled-host delivery still needs manual verification. |
| Codex desktop app | Composer | Continuous typing across EN/RU corrections | Preserve following keys in order and case after replacement, with no mixed-layout first letter | On 2026-10-12, the user reported only the missed `црфеэы` → `what's` correction in a mixed-language fast-typing sample after rebuilding | partial | The contraction was absent from the dictionary; its fix has automated coverage but awaits user retest. This sample does not verify overflow, timeout, focus changes, or rapid typing during Esc undo in the app. |
| Chrome | DuckDuckGo search field | Dictionary auto-fix with fallback | Rewrite `ghbdtn ` to `привет ` after AX rewrite fails | Not run | untested | Confirm exact token and delimiter preservation. |
| Terminal | Shell input | Dictionary auto-fix | Refuse | Not run | untested | Must not rewrite. |
| iTerm2 | Shell input | Dictionary auto-fix | Refuse | Not run | untested | Must not rewrite. |
| Password field | Secure text field | Dictionary auto-fix | Refuse | Not run | untested | Must not rewrite. |
