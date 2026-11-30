import SwiftUI
import UniformTypeIdentifiers

struct AppLayoutsSettingsView: View {
    let appModel: AppModel
    let coordinator: LayoutCoordinator
    @State private var selectedBundleID: String?
    @State private var isChoosingApps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("App Layouts").font(.title2)
            Text("Switch when an app window becomes active. You can change the layout manually afterward.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if appModel.permissionState.accessibility != .granted {
                Text("Enable Accessibility in General to detect active windows.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = appModel.appLayoutRuleMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            Group {
                if appModel.appLayoutRules.isEmpty {
                    ContentUnavailableView("No App Layouts", systemImage: "keyboard",
                                           description: Text("Use + to choose an application."))
                } else {
                    List(appModel.appLayoutRules, selection: $selectedBundleID) { rule in
                        HStack {
                            Text(rule.displayName)
                                .lineLimit(1)
                                .help(rule.displayName)
                            Spacer()
                            Picker("Layout for \(rule.displayName)", selection: Binding(
                                get: { rule.sourceID },
                                set: { coordinator.setAppLayoutSource($0, for: rule.bundleID) }
                            )) {
                                if !appModel.inputSourceOptions.contains(where: { $0.sourceID == rule.sourceID }) {
                                    Text("\(rule.sourceName) (Unavailable)").tag(rule.sourceID)
                                }
                                ForEach(appModel.inputSourceOptions) { source in
                                    Text(source.userFacingName).tag(source.sourceID)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 170)
                        }
                        .padding(.vertical, 8)
                        .tag(rule.bundleID)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                Button { isChoosingApps = true } label: { Image(systemName: "plus") }
                    .help("Add applications")
                    .accessibilityLabel("Add applications")
                Button {
                    guard let selectedBundleID else { return }
                    coordinator.removeAppLayoutRule(bundleID: selectedBundleID)
                    self.selectedBundleID = nil
                } label: { Image(systemName: "minus") }
                    .disabled(selectedBundleID == nil)
                    .help("Remove selected application")
                    .accessibilityLabel("Remove selected application")
                Spacer()
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
        .navigationTitle("App Layouts")
        .fileImporter(isPresented: $isChoosingApps, allowedContentTypes: [.applicationBundle],
                      allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            for url in urls {
                if coordinator.addAppLayoutRule(at: url) {
                    selectedBundleID = Bundle(url: url)?.bundleIdentifier
                }
            }
        }
        .onAppear { coordinator.refreshAppLayoutRules() }
    }
}

