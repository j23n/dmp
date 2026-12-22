#if canImport(Network)
import Foundation
import Network
import Security

/// Opens encrypted connections with Apple's networking. The system checks the server's certificate, and
/// there's no way to connect without encryption.
public struct NetworkStreamOpener: ByteStreamOpener {
    public var timeout: Duration

    public init(timeout: Duration = .seconds(30)) {
        self.timeout = timeout
    }

    public func open(host: String, port: Int, security: MailSecurity) async throws -> any ByteStream {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { throw MailError.cannotConnect(host) }
        let parameters: NWParameters
        switch security {
        case .tls:
            parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        case .startTLS(let service):
            parameters = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
            let framer = NWProtocolFramer.Options(definition: service == .imap ? IMAPSTARTTLSFramer.definition : SMTPSTARTTLSFramer.definition)
            parameters.defaultProtocolStack.applicationProtocols.insert(framer, at: 0)
        }
        let stream = NetworkByteStream(
            connection: NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters),
            timeout: timeout
        )
        try await stream.start()
        return stream
    }
}

final class NetworkByteStream: ByteStream {
    private let connection: NWConnection
    private let timeout: Duration
    private let queue = DispatchQueue(label: "mail-connection")

    init(connection: NWConnection, timeout: Duration) {
        self.connection = connection
        self.timeout = timeout
    }

    func start() async throws {
        let states = AsyncStream<NWConnection.State> { continuation in
            connection.stateUpdateHandler = { state in
                continuation.yield(state)
                switch state {
                case .ready, .failed, .cancelled: continuation.finish()
                default: break
                }
            }
        }
        connection.start(queue: queue)
        try await withDeadline {
            for await state in states {
                switch state {
                case .ready: return
                case .failed(let error): throw Self.mailError(error)
                // Waiting means the system retries by itself, such as without a network. The person is
                // told at once instead.
                case .waiting(let error):
                    self.connection.cancel()
                    throw Self.mailError(error)
                case .cancelled: throw MailError.timedOut
                default: continue
                }
            }
            throw MailError.disconnected
        }
    }

    private static let certificateErrors: Set<OSStatus> = [
        errSSLBadCert, errSSLXCertChainInvalid, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired, errSSLCertNotYetValid, errSSLHostNameMismatch,
    ]

    private static func mailError(_ error: NWError) -> MailError {
        switch error {
        case .posix(STARTTLSFramer.failure): .notEncrypted
        case .tls(let status): certificateErrors.contains(status) ? .untrustedCertificate : .encryptionFailed
        default: .cannotConnect(error.localizedDescription)
        }
    }

    func read() async throws -> Data {
        try await withDeadline {
            try await withCheckedThrowingContinuation { continuation in
                self.connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else if let error {
                        continuation.resume(throwing: MailError.cannotConnect(error.localizedDescription))
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }
        }
    }

    func write(_ data: Data) async throws {
        try await withDeadline {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                self.connection.send(content: data, completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: MailError.cannotConnect(error.localizedDescription))
                    } else {
                        continuation.resume()
                    }
                })
            }
        }
    }

    func close() async {
        connection.cancel()
    }

    /// Runs `body`, and cancels the connection when it takes too long or the task is cancelled. That
    /// makes whatever `body` waits for end with an error.
    private func withDeadline<Result: Sendable>(_ body: @escaping @Sendable () async throws -> Result) async throws -> Result {
        let connection = connection
        let timer = Task { [timeout] in
            try await Task.sleep(for: timeout)
            connection.cancel()
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            try await body()
        } onCancel: {
            connection.cancel()
        }
    }
}

final class IMAPSTARTTLSFramer: STARTTLSFramer {
    override class var label: String { "IMAP STARTTLS" }
    override class var service: MailService { .imap }
}

final class SMTPSTARTTLSFramer: STARTTLSFramer {
    override class var label: String { "SMTP STARTTLS" }
    override class var service: MailService { .smtp }
}

/// Runs the plain-text start of a conversation below the connection, then puts TLS on top. The
/// connection is ready, and hands over its first byte, only once it's encrypted.
class STARTTLSFramer: NWProtocolFramerImplementation {
    /// How the connection fails when the server doesn't agree to encryption.
    static let failure = POSIXErrorCode.EPROTO

    class var label: String { "STARTTLS" }
    class var service: MailService { .smtp }
    class var definition: NWProtocolFramer.Definition { .init(implementation: self) }

    private var handshake: STARTTLSHandshake

    required init(framer: NWProtocolFramer.Instance) { handshake = STARTTLSHandshake(Self.service) }

    func start(framer: NWProtocolFramer.Instance) -> NWProtocolFramer.StartResult { .willMarkReady }

    func handleInput(framer: NWProtocolFramer.Instance) -> Int {
        var received = Data()
        _ = framer.parseInput(minimumIncompleteLength: 1, maximumLength: 1 << 14) { buffer, _ in
            guard let buffer, !buffer.isEmpty else { return 0 }
            received = Data(buffer)
            return buffer.count
        }
        guard !received.isEmpty else { return 1 }
        do {
            switch try handshake.receive(received) {
            case .needsMore: break
            case .send(let data): framer.writeOutput(data: data)
            case .startTLS:
                try framer.prependApplicationProtocol(options: NWProtocolTLS.Options())
                framer.passThroughInput()
                framer.passThroughOutput()
                framer.markReady()
            }
        } catch {
            framer.markFailed(error: .posix(Self.failure))
        }
        return 0
    }

    func handleOutput(framer: NWProtocolFramer.Instance, message: NWProtocolFramer.Message, messageLength: Int, isComplete: Bool) {}
    func wakeup(framer: NWProtocolFramer.Instance) {}
    func stop(framer: NWProtocolFramer.Instance) -> Bool { true }
    func cleanup(framer: NWProtocolFramer.Instance) {}
}
#endif
