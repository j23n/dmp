import Foundation
import Security

/// Mailbox passwords. They stay on this device: they aren't synced and aren't part of backups that are
/// restored on another one.
enum Keychain {
    struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? }
    }

    private static func query(_ account: UUID) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "mailbox",
            kSecAttrAccount: account.uuidString,
        ]
    }

    static func save(_ password: String, for account: UUID) throws {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData] = Data(password.utf8)
        // A background check has to work while the phone is locked.
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func password(for account: UUID) -> String? {
        var request = query(account)
        request[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func remove(_ account: UUID) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
