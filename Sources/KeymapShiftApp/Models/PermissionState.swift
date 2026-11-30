import Foundation

enum RequiredPermission: String, CaseIterable, Identifiable {
    case accessibility

    var id: Self { self }

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: "Allows keyboard events and safe text correction."
        }
    }
}

struct PermissionState: Equatable {
    enum AccessStatus: String, CaseIterable, Codable {
        case granted
        case missing
        case blocked
        case needsUserAction
        case unknown

        var userFacingLabel: String {
            switch self {
            case .granted:
                "Granted"
            case .missing:
                "Missing"
            case .blocked:
                "Blocked"
            case .needsUserAction:
                "Needs User Action"
            case .unknown:
                "Unknown"
            }
        }
    }

    var accessibility: AccessStatus

    static let unknown = PermissionState(accessibility: .unknown)

    var isReadyForManualCorrection: Bool {
        // Our active CGEventTap needs Accessibility, which includes event
        // listening and posting. A separate Input Monitoring grant is redundant.
        accessibility == .granted
    }

    func status(for permission: RequiredPermission) -> AccessStatus {
        switch permission {
        case .accessibility: accessibility
        }
    }

    var missingPermissionNames: [String] {
        var names: [String] = []
        if accessibility != .granted {
            names.append("Accessibility")
        }
        return names
    }

    var missingSummary: String {
        let names = missingPermissionNames
        if names.isEmpty {
            return "All required permissions are granted."
        }
        return "Missing: \(names.joined(separator: ", "))"
    }

    var summary: String {
        "Accessibility: \(accessibility.userFacingLabel)"
    }
}
