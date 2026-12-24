import Foundation
import Security

/// The mailbox passwords and the key for the library's files. The passwords stay on this device: they aren't
/// synced and aren't part of backups that are restored on another one.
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

    private static var libraryKeyQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "library",
            kSecAttrAccount: "key",
        ]
    }

    /// Nil only when there is none. A keychain that can't be read yet is an error, so nobody makes a second key.
    static func libraryKey() throws -> Data? {
        var request = libraryKeyQuery
        request[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return data
    }

    /// Never replaces a key.
    static func save(libraryKey: Data) throws {
        var item = libraryKeyQuery
        item[kSecValueData] = libraryKey
        // Moves to a new device with the files, unlike the passwords, or they couldn't be read there. A
        // background check has to work while the phone is locked.
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
