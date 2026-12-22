import Foundation
import Mail
import Network
import Synchronization
import Testing

struct EncryptionTests {
    /// A server that doesn't offer encryption must not see a password or a mail.
    @Test func aPlainServerGetsNoMoreThanAGreeting() async throws {
        let server = try PlainMailServer()
        let port = try await server.start()
        defer { server.stop() }

        await #expect(throws: MailError.self) {
            _ = try await NetworkStreamOpener(timeout: .seconds(10)).open(host: "127.0.0.1", port: port, security: .smtpStartTLS)
        }

        let commands = server.received.split(separator: "\r\n")
        #expect(commands.count == 1)
        #expect(commands.first?.hasPrefix("EHLO") == true)
    }
}

/// Greets, and answers EHLO without STARTTLS.
private final class PlainMailServer: Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "plain-mail-server")
    private let log = Mutex("")

    var received: String { log.withLock { $0 } }

    init() throws {
        listener = try NWListener(using: .tcp)
    }

    func start() async throws -> Int {
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            connection.send(content: Data("220 mail.example.com ESMTP\r\n".utf8), completion: .idempotent)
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
            connection.send(content: Data("250-mail.example.com\r\n250 AUTH PLAIN\r\n".utf8), completion: .idempotent)
            listen(to: connection)
        }
    }
}
