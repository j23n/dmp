import CoreTransferable
import Foundation
import Model
import Storage
import SwiftUI
import UniformTypeIdentifiers

/// A mail's original, decrypted when it's shared.
struct SharedMail: Transferable {
    let store: LibraryStore
    let caseID: PrivacyCase.ID
    let mailID: CaseMail.ID

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .emailMessage) { mail in
            guard let data = await mail.store.original(of: mail.mailID, in: mail.caseID) else { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
        .suggestedFileName { "\($0.mailID.uuidString).eml" }
    }
}

/// The photo of a note, decrypted when it's shared.
struct SharedPhoto: Transferable {
    let store: LibraryStore
    let caseID: PrivacyCase.ID
    let noteID: CaseNote.ID

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { photo in
            guard let data = await photo.store.photo(of: photo.noteID, in: photo.caseID) else { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
        .suggestedFileName { "\($0.noteID.uuidString).jpg" }
    }
}

/// A readable folder of the library or of one case, which the system saves where the person chooses.
struct ExportedFolder: FileDocument {
    static let readableContentTypes = [UTType.folder]

    /// The contents by their path in the folder.
    let files: [String: Data]
    let isComplete: Bool

    init(files: [String: Data], isComplete: Bool) {
        self.files = files
        self.isComplete = isComplete
    }

    /// Exports are only written.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { wrapper }

    var wrapper: FileWrapper { Self.folder(files.map { (path: $0.key.split(separator: "/"), data: $0.value) }) }

    private static func folder(_ files: [(path: [Substring], data: Data)]) -> FileWrapper {
        var children: [String: FileWrapper] = [:]
        for (name, entries) in Dictionary(grouping: files, by: { $0.path.first ?? "" }) {
            if let file = entries.first, file.path.count == 1 {
                children[String(name)] = FileWrapper(regularFileWithContents: file.data)
            } else {
                children[String(name)] = folder(entries.map { (path: Array($0.path.dropFirst()), data: $0.data) })
            }
        }
        return FileWrapper(directoryWithFileWrappers: children)
    }
}

/// Readable copies for previews and other apps, which can't open the encrypted files. They go when the
/// preview closes, when the Mac app quits and when the app starts.
enum TemporaryCopies {
    private static let folder = URL.temporaryDirectory.appending(path: "Copies", directoryHint: .isDirectory)

    static func add(_ data: Data, named name: String) throws -> URL {
        let place = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let url = place.appending(path: name)
        try data.write(to: url)
        return url
    }

    static func remove(_ copy: URL) { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }

    static func removeAll() { try? FileManager.default.removeItem(at: folder) }
}
