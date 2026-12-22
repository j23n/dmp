import Foundation
@testable import Mail
import Testing

/// A server that follows a script: each answer waits for the client's line that starts it.
actor ScriptedStream: ByteStream {
    private var output: Data
    private var answers: [(expect: String, reply: String)]
    private(set) var written = ""
    private let chunk: Int

    init(greeting: String, _ answers: [(String, String)], chunk: Int = 7) {
        output = Data(greeting.utf8)
        self.answers = answers.map { (expect: $0.0, reply: $0.1) }
        self.chunk = chunk
    }

    func read() async throws -> Data {
        // Small pieces, since a network cuts wherever it likes.
        defer { output = Data(output.dropFirst(chunk)) }
        return Data(output.prefix(chunk))
    }

    func write(_ data: Data) async throws {
        let text = String(decoding: data, as: UTF8.self)
        written += text
        guard let next = answers.first else { return }
        #expect(next.expect.isEmpty || text.contains(next.expect), "expected \(next.expect), got \(text)")
        output += Data(next.reply.utf8)
        answers.removeFirst()
    }

    func close() async {}
}

struct IMAPTests {
    static let signIn = [
        ("CAPABILITY", "* CAPABILITY IMAP4rev1 AUTH=PLAIN\r\na1 OK done\r\n"),
        ("AUTHENTICATE PLAIN", "+ \r\n"),
        (Data("\0me\0pässword".utf8).base64EncodedString(), "a2 OK in\r\n"),
        ("CAPABILITY", "* CAPABILITY IMAP4rev1 MOVE\r\na3 OK done\r\n"),
    ]

    func client(_ answers: [(String, String)]) async throws -> (IMAPClient, ScriptedStream) {
        let stream = ScriptedStream(greeting: "* OK ready\r\n", Self.signIn + answers)
        let client = IMAPClient(stream: stream)
        try await client.signIn(username: "me", password: "pässword")
        return (client, stream)
    }

    @Test func readsFolders() async throws {
        let (client, _) = try await client([
            ("LIST", "* LIST (\\HasNoChildren) \"/\" INBOX\r\n* LIST (\\Trash) \"/\" \"Gel&APY-schte Objekte\"\r\n* LIST (\\Noselect) \"/\" {7}\r\n[Gmail]\r\na4 OK done\r\n"),
        ])
        #expect(try await client.folders() == [
            MailFolder(name: "INBOX"), MailFolder(name: "Gelöschte Objekte", role: .trash), MailFolder(name: "[Gmail]", isSelectable: false),
        ])
    }

    @Test func readsMailWithBracketsAndLineBreaks() async throws {
        let body = "Subject: a) \"b\" {3}\r\n\r\n* 1 FETCH ()\r\na4 OK no\r\n"
        let (client, _) = try await client([
            ("UID FETCH 9 (UID BODY.PEEK[])", "* 3 FETCH (UID 9 BODY[] {\(body.utf8.count)}\r\n\(body) FLAGS (\\Seen))\r\n* 4 EXISTS\r\na4 OK done\r\n"),
        ])
        #expect(try await client.message(9) == Data(body.utf8))
    }

    @Test func searchesInQuotes() async throws {
        let (client, stream) = try await client([("UID SEARCH", "* SEARCH 5 3\r\na4 OK done\r\n")])
        let criteria = SearchCriteria.and([.since(Date(timeIntervalSince1970: 0)), .any([.from("a\"b"), .subject("x"), .header("References", "y")])])
        #expect(try await client.search(criteria) == [3, 5])
        #expect(await stream.written.contains(#"UID SEARCH (SINCE 1-Jan-1970 OR FROM "a\"b" OR SUBJECT "x" HEADER References "y")"#))
    }

    @Test func tellsAWrongPassword() async throws {
        let stream = ScriptedStream(greeting: "* OK ready\r\n", [Self.signIn[0], Self.signIn[1], ("", "a2 NO [AUTHENTICATIONFAILED] no\r\n")])
        await #expect(throws: MailError.signInRefused("NO [AUTHENTICATIONFAILED] no")) {
            try await IMAPClient(stream: stream).signIn(username: "me", password: "wrong")
        }
    }

    @Test func endsWhenTheServerHangsUp() async throws {
        let (client, _) = try await client([("LIST", "* LIST (")])
        await #expect(throws: MailError.disconnected) { try await client.folders() }
    }

    @Test(arguments: ["Gelöschte Objekte", "A&B", "日本語", "Privacy requests/2026", "🎉"]) func encodesFolderNames(name: String) {
        let encoded = FolderName.encode(name)
        #expect(encoded.utf8.allSatisfy { (0x20...0x7E).contains($0) })
        #expect(FolderName.decode(encoded) == name)
    }
}

struct FolderPlaceTests {
    @Test func aBridgeKeepsFoldersBelowAParent() {
        let folders = [MailFolder(name: "INBOX"), MailFolder(name: "Labels", isSelectable: false), MailFolder(name: "Folders", isSelectable: false), MailFolder(name: "Folders/Trips")]
        #expect(MailFolder.places(for: "Remove me", among: folders) == ["Remove me", "Folders/Remove me", "INBOX/Remove me", "Labels/Remove me"])
        #expect(MailFolder.places(for: "Labels/x", among: folders) == ["Labels/x"])
    }

    @Test func someServersKeepEverythingBelowTheInbox() {
        #expect(MailFolder.places(for: "a", among: [MailFolder(name: "INBOX", delimiter: ".")]) == ["a", "INBOX.a"])
    }

    @Test(arguments: [("Folders/Remove me", "Remove me"), ("INBOX.a", "a"), ("Archive/2026", "Archive/2026"), ("Folders/", "Folders/")])
    func showsThePlainName(name: String, plain: String) {
        #expect(MailFolder.plainName(name) == plain)
    }
}

struct IMAPUpgradeTests {
    @Test func upgradesToTLS() throws {
        var handshake = STARTTLSHandshake(.imap)
        #expect(try handshake.receive(Data("* OK [CAPABILITY IMAP4rev1 START".utf8)) == .needsMore)
        #expect(try handshake.receive(Data("TLS] ready\r\n".utf8)) == .send(Data("S1 STARTTLS\r\n".utf8)))
        #expect(try handshake.receive(Data("* CAPABILITY IMAP4rev1\r\n".utf8)) == .needsMore)
        #expect(try handshake.receive(Data("S1 OK go\r\n".utf8)) == .startTLS)
    }

    @Test(arguments: ["S1 BAD unknown\r\n", "S1 NO\r\n", "S1 OK go\r\n* CAPABILITY injected\r\n"]) func neverGoesOnUnencrypted(answer: String) throws {
        var handshake = STARTTLSHandshake(.imap)
        _ = try handshake.receive(Data("* OK ready\r\n".utf8))
        #expect(throws: MailError.notEncrypted) { try handshake.receive(Data(answer.utf8)) }
    }

    @Test func refusesASessionThatIsSignedInAlready() {
        var handshake = STARTTLSHandshake(.imap)
        #expect(throws: MailError.notEncrypted) { try handshake.receive(Data("* PREAUTH hello\r\n".utf8)) }
    }
}

struct SMTPTests {
    @Test func stuffsDots() {
        #expect(SMTPClient.dotStuffed(Data(".a\r\nb\r\n.\r\n".utf8)) == Data("..a\r\nb\r\n..\r\n.\r\n".utf8))
        #expect(SMTPClient.dotStuffed(Data("a".utf8)) == Data("a\r\n.\r\n".utf8))
    }

    @Test func upgradesToTLS() throws {
        var handshake = STARTTLSHandshake(.smtp)
        #expect(try handshake.receive(Data("220-hello\r\n220 rea".utf8)) == .needsMore)
        #expect(try handshake.receive(Data("dy\r\n".utf8)) == .send(Data("EHLO [127.0.0.1]\r\n".utf8)))
        #expect(try handshake.receive(Data("250-x\r\n250-STARTTLS\r\n250 SIZE\r\n".utf8)) == .send(Data("STARTTLS\r\n".utf8)))
        #expect(try handshake.receive(Data("220 go\r\n".utf8)) == .startTLS)
    }

    @Test func neverGoesOnUnencrypted() throws {
        var without = STARTTLSHandshake(.smtp)
        _ = try without.receive(Data("220 ready\r\n".utf8))
        #expect(throws: MailError.notEncrypted) { try without.receive(Data("250 x\r\n".utf8)) }

        var injected = STARTTLSHandshake(.smtp)
        _ = try injected.receive(Data("220 ready\r\n".utf8))
        _ = try injected.receive(Data("250 STARTTLS\r\n".utf8))
        #expect(throws: MailError.notEncrypted) { try injected.receive(Data("220 go\r\n250 injected\r\n".utf8)) }
    }
}
