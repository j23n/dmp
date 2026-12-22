import Foundation

/// The plain-text conversation before a connection becomes encrypted. It ends with `STARTTLS`, and is
/// kept apart from the network so it can be tested without one.
public struct STARTTLSHandshake: Sendable {
    public enum Action: Hashable, Sendable {
        case needsMore
        case send(Data)
        case startTLS
    }

    private enum State { case greeting, hello, upgrade }
    private static let tag = "S1"

    private let service: MailService
    private var state = State.greeting
    private var buffer = Data()
    private var offersTLS = false

    public init(_ service: MailService) { self.service = service }

    /// Takes what the server sent and says what to do next. It never goes on in plain text, which is what
    /// someone in between would like.
    public mutating func receive(_ data: Data) throws -> Action {
        buffer += data
        guard buffer.count < 1 << 16 else { throw MailError.unexpectedResponse("handshake too long") }
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            buffer = Data(buffer[buffer.index(after: end)...])
            let action = switch service {
            case .imap: try imap(line)
            case .smtp: try smtp(line)
            }
            guard let action else { continue }
            // Anything after the server's yes was put there by someone else.
            if action == .startTLS, !buffer.isEmpty { throw MailError.notEncrypted }
            return action
        }
        return .needsMore
    }

    private mutating func imap(_ line: String) throws -> Action? {
        let text = line.uppercased()
        switch state {
        case .greeting, .hello:
            // A session that is signed in already can't be encrypted any more.
            guard !text.hasPrefix("* PREAUTH") else { throw MailError.notEncrypted }
            guard text.hasPrefix("* OK") else { throw MailError.cannotConnect(line) }
            state = .upgrade
            return .send(Data("\(Self.tag) STARTTLS\r\n".utf8))
        case .upgrade:
            if text.hasPrefix("* ") { return nil }
            guard text.hasPrefix("\(Self.tag) OK") else { throw MailError.notEncrypted }
            return .startTLS
        }
    }

    private mutating func smtp(_ line: String) throws -> Action? {
        guard let code = Int(line.prefix(3)) else { throw MailError.unexpectedResponse(line) }
        if state == .hello, line.dropFirst(4).uppercased().hasPrefix("STARTTLS") { offersTLS = true }
        if line.dropFirst(3).first == "-" { return nil }
        switch state {
        case .greeting:
            guard code == 220 else { throw MailError.cannotConnect(line) }
            state = .hello
            return .send(Data("\(SMTPClient.hello)\r\n".utf8))
        case .hello:
            guard code == 250, offersTLS else { throw MailError.notEncrypted }
            state = .upgrade
            return .send(Data("STARTTLS\r\n".utf8))
        case .upgrade:
            guard code == 220 else { throw MailError.notEncrypted }
            return .startTLS
        }
    }
}
