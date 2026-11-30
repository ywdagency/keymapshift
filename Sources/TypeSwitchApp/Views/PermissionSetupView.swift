import AppKit
import SwiftUI

/// A local illustration, not an interactive system permission control.
struct PermissionSetupView: View {
    let appModel: AppModel
    let requestAccess: () -> Void
    let refresh: () -> Void
    let finish: () -> Void
    var applicationURL: URL = Bundle.main.bundleURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var highlight = false

    private var phase: PermissionSetupPhase {
        PermissionSetupPhase(permission: appModel.permissionState, monitoring: appModel.monitoringState)
    }
    private var granted: Bool { appModel.permissionState.isReadyForManualCorrection }
    private var ready: Bool { phase == .ready }
    private var appName: String { applicationURL.deletingPathExtension().lastPathComponent }
    private var paneName: String {
        if #available(macOS 27, *) { "Device Control and Data Access" } else { "Accessibility" }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                applicationIcon(size: 48)
                VStack(alignment: .leading, spacing: 5) {
                    Text(ready ? "You’re ready to type" : "Set up TypeSwitch")
                        .font(.system(size: 24))
                    Text(ready ? "TypeSwitch is running in your menu bar." : "One permission to detect the layout and safely correct your text.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 56, alignment: .top)
            .padding(.bottom, 28)

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Accessibility").font(.system(size: 14))
                    Text(RequiredPermission.accessibility.purpose)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Label(granted ? "Allowed" : "Not enabled", systemImage: granted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(granted ? Color.green : Color.secondary)
                    .accessibilityIdentifier("permission-status")
            }
            .padding(.horizontal, 18)
            .frame(height: 68)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .padding(.bottom, 32)

            HStack(alignment: .top, spacing: 28) {
                instructions.frame(width: 224, height: 298, alignment: .topLeading)
                illustration.frame(width: 452, height: 298)
            }
            .padding(.bottom, 28)
            Divider().padding(.bottom, 18)
            HStack {
                Text("Private by design. Everything stays on this Mac.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                if !ready {
                    Button("Not Now", action: finish).buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Button(ready ? "Done" : "Check Again", action: ready ? finish : refresh)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(height: 28)
        }
        .padding(28)
        .frame(width: 760, height: 612)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(instructionTitle).font(.system(size: 20))
                .frame(height: 28, alignment: .leading).padding(.top, 6)
            Text(instructionBody).font(.system(size: 14)).foregroundStyle(.secondary)
                .frame(height: 60, alignment: .topLeading).padding(.top, 8)
            Group {
                if phase == .needsAccess {
                    Button(action: requestAccess) {
                        Text("Open System Settings").frame(maxWidth: .infinity)
                    }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("open-permission-settings")
                } else if phase == .monitoringFailed {
                    Button("Try Again", action: refresh)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                } else if phase == .starting {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Starting…") }
                } else {
                    Color.clear
                }
            }
            .frame(height: 34).padding(.top, 24)
            Text(ready ? "Try typing a word in a supported editor." : "Not in the list? Drag this app into the list in System Settings.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(height: 34, alignment: .topLeading).padding(.top, 28)
            Group {
                if ready {
                    Text("ghbdtn  →  привет").font(.system(size: 17))
                        .accessibilityLabel("Example correction: wrong keyboard layout to Russian")
                } else {
                    HStack(spacing: 10) {
                        applicationIcon(size: 36)
                        Text(applicationURL.lastPathComponent).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 54)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
                    .onDrag { NSItemProvider(object: applicationURL as NSURL) }
                    .help("Drag this application into the System Settings list")
                    .accessibilityLabel("Drag \(appName) into System Settings, or use Show in Finder")
                    .contextMenu {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([applicationURL])
                        }
                    }
                }
            }
            .frame(height: 54).padding(.top, 22)
        }
    }

    private var illustration: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("SYSTEM SETTINGS · EXAMPLE")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .padding(.top, 18)
            Text(paneName).font(.system(size: 17)).padding(.top, 20)
            Text(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
                 ? "On earlier macOS versions: Accessibility" : "Privacy & Security → Accessibility")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 8)
            HStack(spacing: 16) {
                applicationIcon(size: 48)
                Text(appName).font(.system(size: 15)).lineLimit(1)
                Spacer(minLength: 0)
                Toggle("Illustrated permission switch", isOn: .constant(granted))
                    .labelsHidden().toggleStyle(.switch).allowsHitTesting(false).focusable(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(height: 82)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(granted ? Color.green : Color.accentColor.opacity(highlight ? 0.55 : 1), lineWidth: 2)
            }
            .padding(.horizontal, -4).padding(.top, 32)
            Text(granted ? "Permission detected automatically" : "Enable the switch next to \(appName)")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 32)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
        .accessibilityElement(children: .combine)
        .onAppear { updateHighlight() }
        .onChange(of: reduceMotion) { updateHighlight() }
    }

    private func applicationIcon(size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: applicationURL.path))
            .resizable().scaledToFit().padding(size / 8)
            .frame(width: size, height: size)
            .background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: size * 10 / 48))
            .accessibilityHidden(true)
    }

    private var instructionTitle: String {
        switch phase {
        case .needsAccess: "Turn on TypeSwitch"
        case .starting: "Starting TypeSwitch"
        case .ready: "All set"
        case .monitoringFailed: "Let’s try again"
        }
    }
    private var instructionBody: String {
        switch phase {
        case .needsAccess: "Open the setting and enable the switch next to \(appName)."
        case .starting: "Access is allowed. Waiting for keyboard monitoring to start."
        case .ready: "Your text stays on this Mac. Use the menu bar icon to open settings."
        case .monitoringFailed: "Access is allowed, but keyboard monitoring could not start. Try again or reopen this app."
        }
    }

    private func updateHighlight() {
        if reduceMotion {
            withAnimation(nil) { highlight = false }
        } else {
            highlight = false
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { highlight = true }
        }
    }
}
