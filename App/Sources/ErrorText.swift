import Directory
import Engine
import Foundation
import Mail
import Storage

/// Errors in words that say what to do.
enum ErrorText {
    static func describe(_ error: any Error) -> String {
        switch error {
        case let error as MailError: describe(error)
        case let error as RequestError: describe(error)
        case LibraryError.wrongKey:
            String(localized: "Your cases are encrypted, and the key for them isn’t in this device’s keychain.")
        case LibraryError.notAnExport:
            String(localized: "This folder isn’t an export of this app.")
        case is PasswordExport.ImportError:
            String(localized: "This file has no column with web addresses. Export your passwords as a CSV file and try again.")
        default: error.localizedDescription
        }
    }

    private static func describe(_ error: MailError) -> String {
        switch error {
        case .invalidAddress(let address): String(localized: "“\(address)” is not a mail address.")
        case .disconnected: String(localized: "The mail server closed the connection. Try again in a moment.")
        case .timedOut: String(localized: "The mail server didn't answer in time.")
        case .cannotConnect(let reason): String(localized: "No connection to the mail server: \(reason)")
        case .signInRefused: String(localized: "The mail server refused the sign-in. Check the address and the password. Many providers want an app password or have IMAP switched off.")
        case .refused(let reason): String(localized: "The mail server refused: \(reason)")
        case .unexpectedResponse: String(localized: "The mail server answered in a way the app doesn't understand.")
        case .moveUnsupported: String(localized: "This mail server can't move mail, so requests stay in the inbox.")
        case .noSuchFolder(let name): String(localized: "There is no folder named “\(name)” in the mailbox.")
        case .notEncrypted: String(localized: "The mail server doesn't offer an encrypted connection, so nothing was sent.")
        case .untrustedCertificate: String(localized: "This device doesn’t trust the mail server’s certificate. If it’s your own server or a program on this Mac, add its certificate to the keychain and trust it there.")
        case .encryptionFailed: String(localized: "The mail server and the app didn’t agree on encryption. SSL/TLS and STARTTLS usually have different ports.")
        }
    }

    private static func describe(_ error: RequestError) -> String {
        switch error {
        case .noMailbox: String(localized: "Connect a mailbox first.")
        case .missingName: String(localized: "Enter your name in the settings first. Companies need it to find your data.")
        case .missingContact(let company): String(localized: "\(company) has no privacy contact yet.")
        case .missingPassword(let address): String(localized: "The password for \(address) is missing on this device. Connect the mailbox again.")
        case .replyArrived: String(localized: "New mail in this case just arrived, so nothing was sent. Read it first.")
        case .notFound: String(localized: "This case no longer exists.")
        }
    }
}
