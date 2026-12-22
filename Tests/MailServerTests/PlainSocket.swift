import Foundation
import Mail
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

private func closeDescriptor(_ descriptor: Int32) { _ = close(descriptor) }

/// An unencrypted connection to the test server on this computer. The app has nothing like it.
final class PlainSocket: ByteStream, @unchecked Sendable {
    private let descriptor: Int32
    private let queue = DispatchQueue(label: "plain-socket", attributes: .concurrent)

    init(port: Int) throws {
        // Writing after the server hung up is an error here, not the end of the tests.
        signal(SIGPIPE, SIG_IGN)
        #if canImport(Glibc)
        descriptor = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { throw MailError.cannotConnect("port \(port)") }
    }

    deinit { closeDescriptor(descriptor) }

    func read() async throws -> Data {
        await withCheckedContinuation { continuation in
            queue.async { [descriptor] in
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = recv(descriptor, &buffer, buffer.count, 0)
                continuation.resume(returning: Data(buffer.prefix(max(count, 0))))
            }
        }
    }

    func write(_ data: Data) async throws {
        var sent = 0
        let bytes = [UInt8](data)
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { send(descriptor, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { throw MailError.disconnected }
            sent += count
        }
    }

    func close() async { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
}

struct PlainOpener: ByteStreamOpener {
    func open(host: String, port: Int, security: MailSecurity) async throws -> any ByteStream { try PlainSocket(port: port) }
}
