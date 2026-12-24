import Foundation

/// Encrypts what the library keeps. The app's uses CryptoKit with a key from the keychain
/// (`LibraryCipher`), which this module can't import on Linux.
public protocol FileCipher: Sendable {
    func encrypt(_ data: Data) throws -> Data
    /// Throws when the data was encrypted with another key or has changed since.
    func decrypt(_ data: Data) throws -> Data
}

public enum LibraryError: Error, Equatable {
    /// The files are encrypted, and the key for them is missing or a different one.
    case wrongKey
    /// The file isn't one that the library wrote.
    case notEncrypted
    /// The folder to import isn't one that the app exported.
    case notAnExport
}
