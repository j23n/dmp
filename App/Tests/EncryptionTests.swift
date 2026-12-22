import Foundation
import Mail
import Network
import Synchronization
import Testing

struct EncryptionTests {
    /// A server that doesn't offer encryption must not see a password or a mail.
    @Test(arguments: [
        (MailService.smtp, "220 mail.example.com ESMTP\r\n", "250-mail.example.com\r\n250 AUTH PLAIN\r\n", "EHLO"),
        (MailService.imap, "* OK ready\r\n", "S1 BAD unknown command\r\n", "S1 STARTTLS"),
    ])
    func aPlainServerGetsNoMoreThanAGreeting(service: MailService, greeting: String, answer: String, command: String) async throws {
        let server = try PlainMailServer(greeting: greeting, answer: answer)
        let port = try await server.start()
        defer { server.stop() }

        await #expect(throws: MailError.notEncrypted) {
            _ = try await NetworkStreamOpener(timeout: .seconds(10)).open(host: "127.0.0.1", port: port, security: .startTLS(service))
        }

        let commands = server.received.split(separator: "\r\n")
        #expect(commands.count == 1)
        #expect(commands.first?.hasPrefix(command) == true)
    }

    @Test func aPortWithoutTLSIsNamedAsTheReason() async throws {
        let server = try PlainMailServer(greeting: "220 mail.example.com ESMTP\r\n", answer: "500 what\r\n")
        let port = try await server.start()
        defer { server.stop() }

        await #expect(throws: MailError.encryptionFailed) {
            _ = try await NetworkStreamOpener(timeout: .seconds(10)).open(host: "127.0.0.1", port: port, security: .tls)
        }
    }
}

/// Greets, and answers without offering encryption.
private final class PlainMailServer: Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "plain-mail-server")
    private let log = Mutex("")

    var received: String { log.withLock { $0 } }

    private let greeting: String
    private let answer: String

    init(greeting: String, answer: String) throws {
        self.greeting = greeting
        self.answer = answer
        listener = try NWListener(using: .tcp)
    }

    func start() async throws -> Int {
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            connection.send(content: Data(greeting.utf8), completion: .idempotent)
            listen(to: connection)
        }
        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready: return try Int(#require(listener.port).rawValue)
            case .failed(let error): throw error
            default: continue
            }
        }
        throw CancellationError()
    }

    func stop() {
        listener.cancel()
    }

    private func listen(to connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [self] data, _, _, _ in
            guard let data, !data.isEmpty else { return }
            log.withLock { $0 += String(decoding: data, as: UTF8.self) }
            connection.send(content: Data(answer.utf8), completion: .idempotent)
            listen(to: connection)
        }
    }
}
