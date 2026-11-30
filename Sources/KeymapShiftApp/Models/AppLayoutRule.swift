import Foundation

struct AppLayoutRule: Codable, Equatable, Identifiable {
    var id: String { bundleID }
    let bundleID: String
    var displayName: String
    var sourceID: String
    var sourceName: String
}
