import Foundation

/// A question macOS is asking on the Mac's screen. See `MacDialog` in `mac-agent/`.
struct MacDialog: Decodable, Equatable, Identifiable {
    struct Button: Decodable, Equatable, Identifiable {
        let id: Int
        let title: String
    }

    let id: String
    let title: String
    let detail: String
    let buttons: [Button]
    let canAnswer: Bool
    let allow: Int?
    let deny: Int?
}
