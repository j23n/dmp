import CryptoKit
import Foundation
import Storage

/// Encrypts the library's files with AES-GCM.
struct LibraryCipher: FileCipher {
    let key: SymmetricKey

    init(key: SymmetricKey = SymmetricKey(size: .bits256)) { self.key = key }

    /// With the key from the keychain. The first start makes one, but never while there are files that need
    /// another: they couldn't be read again.
    init(forLibraryIn folder: URL) throws {
        if let saved = try Keychain.libraryKey() {
            self.init(key: SymmetricKey(data: saved))
            return
        }
        guard try !LibraryStore.hasEncryptedFiles(in: folder) else { throw LibraryError.wrongKey }
        self.init()
        try Keychain.save(libraryKey: key.withUnsafeBytes { Data($0) })
    }

    func encrypt(_ data: Data) throws -> Data {
        guard let sealed = try AES.GCM.seal(data, using: key).combined else { throw CryptoKitError.incorrectParameterSize }
        return sealed
    }

    func decrypt(_ data: Data) throws -> Data { try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key) }
}
