import Foundation
import Security

/// A paired Mac and every address it might answer at.
struct SavedMac: Codable, Equatable {
    var name: String
    var token: String
    var addresses: [URL]
    var lastWorking: URL?

    /// Best first: whichever worked last, then the order they were learned in.
    var candidates: [URL] {
        guard let lastWorking else { return addresses }
        return [lastWorking] + addresses.filter { $0 != lastWorking }
    }
}

/// Keeps the pairing in the Keychain, since its token gives full control of the Mac.
enum MacStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "macdeck.pairing",
        kSecAttrAccount as String: "mac"
    ]

    static func load() -> SavedMac? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(SavedMac.self, from: data)
    }

    static func save(_ mac: SavedMac?) {
        guard let mac, let data = try? JSONEncoder().encode(mac) else {
            SecItemDelete(query as CFDictionary)
            return
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
    }
}
