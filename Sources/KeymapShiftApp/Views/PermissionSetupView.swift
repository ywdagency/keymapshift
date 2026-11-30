import AppKit
import SwiftUI

struct PermissionSetupView: View {
    let appModel: AppModel
    let requestAccess: () -> Void
    let refresh: () -> Void
    let finish: () -> Void
    var applicationURL: URL = Bundle.main.bundleURL

    @State private var showingHelp = false

    private var phase: PermissionSetupPhase {
        PermissionSetupPhase(permission: appModel.permissionState, monitoring: appModel.monitoringState)
    }

    private var appName: String { applicationURL.deletingPathExtension().lastPathComponent }

    var body: some View {
        VStack(spacing: 0) {
            appIcon(size: 48)
            Text(title)
                .font(.system(size: 22, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 12)
            Text(instruction)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            Group {
                switch phase {
                case .needsAccess:
                    primaryButton("Open System Settings", action: requestAccess)
                        .accessibilityIdentifier("open-permission-settings")
                case .starting:
                    ProgressView().controlSize(.small).accessibilityLabel("Starting KeymapShift")
                case .monitoringFailed:
                    primaryButton("Try Again", action: refresh)
                case .ready:
                    primaryButton("Done", action: finish)
                }
            }
            .padding(.top, 24)

            if phase == .needsAccess {
                Button("Can’t find \(appName)?") { showingHelp = true }
                    .buttonStyle(.link)
                    .font(.caption)
                    .padding(.top, 14)
                    .popover(isPresented: $showingHelp) { help }
            }
        }
        .padding(24)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: phase) { showingHelp = false }
        .onDisappear { showingHelp = false }
    }

    private func primaryButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .frame(width: 224)
        .keyboardShortcut(.defaultAction)
    }

    private var title: String {
        switch phase {
        case .needsAccess: "Allow keyboard correction"
        case .starting: "Starting \(appName)…"
        case .ready: "\(appName) is ready"
        case .monitoringFailed: "Keyboard monitoring couldn’t start"
        }
    }

    private var instruction: String {
        switch phase {
        case .needsAccess: "In System Settings, turn on the switch next to \(appName)."
        case .starting: "Accessibility is enabled."
        case .ready: "You can find \(appName) in the menu bar."
        case .monitoringFailed: "Try again, or quit and reopen \(appName)."
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Drag this app into the list in System Settings.")
            HStack(spacing: 8) {
                appIcon(size: 28)
                Text(applicationURL.lastPathComponent)
                Spacer()
                Image(systemName: "circle.grid.2x3.fill").foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .onDrag { NSItemProvider(object: applicationURL as NSURL) }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([applicationURL])
            }
        }
        .padding(16)
        .frame(width: 260)
    }

    private func appIcon(size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: applicationURL.path))
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
