import Foundation
import Security

/// The reader's own keys for the online voices, in this device's Keychain and nowhere else.
public enum VoiceService: String, CaseIterable, Sendable {
    case elevenLabs = "elevenlabs"
    case gemini = "gemini"

    /// Whether a pasted text can be a key of this service, checked before anything is sent.
    public func looksRight(_ key: String) -> Bool {
        guard (20...200).contains(key.count), key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-.".contains($0)) }) else { return false }
        return switch self {
        case .elevenLabs: key.hasPrefix("sk_")
        case .gemini: key.hasPrefix("AIza") || key.hasPrefix("AQ.")
        }
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "espada.voz.\(rawValue)",
         kSecAttrAccount as String: "key"]
    }

    public var key: String? {
        var q = query
        q[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult public func save(_ key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard looksRight(key) else { return false }
        remove()
        var q = query
        q[kSecValueData as String] = Data(key.utf8)
        // Reading goes on behind the lock screen, so the key must be readable there.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    public func remove() { SecItemDelete(query as CFDictionary) }
}
