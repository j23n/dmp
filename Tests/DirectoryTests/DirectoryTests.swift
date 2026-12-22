@testable import Directory
import Foundation
import Model
import Testing

let now = Date(timeIntervalSince1970: 1_800_000_000)

struct DomainNameTests {
    @Test(arguments: [
        ("https://accounts.spotify.com/login?x=1", "spotify.com"), ("www.amazon.co.uk", "amazon.co.uk"), ("HTTPS://Example.ORG:8443/", "example.org"),
        ("https://user:pass@shop.example.de/", "example.de"),
    ])
    func findsTheRegisteredDomain(address: String, expected: String) {
        #expect(DomainName.registrable(ofAddress: address) == expected)
    }

    @Test(arguments: ["", "androidapp://com.spotify.music", "http://192.168.0.1", "https://localhost", "http://fritz.box", "http://[::1]/", "router", "chrome://x.y"])
    func leavesOutWhatIsNoCompany(address: String) {
        #expect(DomainName.registrable(ofAddress: address) == nil)
    }
}

struct CompanyDirectoryTests {
    let directory = CompanyDirectory.bundled

    @Test func holdsTheBundledData() {
        #expect(directory.companies.count > 3000)
        #expect(directory.company(domain: "open.spotify.com", country: "de")?.email == "privacy@spotify.com")
        #expect(directory.company(domain: "gmail.com", country: "de") == nil)
        #expect(directory.company(domain: "nobody-has-this.example", country: "de") == nil)
        #expect(!Authority.of(country: "ie").isEmpty)
        #expect(Authority.of(country: "de").count >= 17)
    }

    @Test func prefersTheBranchOfTheCountry() {
        #expect(directory.company(domain: "vinted.fr", country: "fr")?.countries.contains("fr") == true)
    }

    @Test func searches() {
        #expect(directory.search("spotify", country: "de").first?.id == "spotify")
        #expect(directory.search("x", country: "de").isEmpty)
        #expect(!directory.search("muenchen", country: "de").isEmpty || !directory.search("münchen", country: "de").isEmpty)
    }

    @Test func offersServicesPeopleKnow() {
        let list = directory.starterList(country: "de")
        #expect(list.count > 30)
        #expect(list.first?.displayName == "Spotify")
        #expect(!list.contains { $0.isSensitive })
    }

    @Test func keepsWhatErasureCanHarm() throws {
        let builder = QueueBuilder(country: "de")
        for domain in ["deutsche-bank.de", "google.com", "paypal.com"] {
            let item = builder.item(forDomain: domain, source: .passwordExport, now: now)
            #expect(item.isSensitive && item.mark == .keep, "\(domain)")
        }
        #expect(builder.item(forDomain: "spotify.com", source: .passwordExport, now: now).mark == .undecided)
    }

    @Test func mergesWithoutLosingAChoice() {
        let builder = QueueBuilder(country: "de")
        var known = builder.item(forDomain: "spotify.com", source: .passwordExport, accountEmails: ["a@example.org"], now: now)
        known.mark = .access
        let filed = builder.item(forDomain: "news.spotify.com", source: .filedMail, accountEmails: ["A@example.org", "b@example.org"], now: now)
        let queue = QueueBuilder.merge([filed, builder.item(forDomain: "unknown-shop.org", source: .manual, now: now)], into: [known])
        #expect(queue.count == 2)
        #expect(queue[0].mark == .access)
        #expect(queue[0].accountEmails == ["a@example.org", "b@example.org"])
    }
}

struct PasswordExportTests {
    @Test(arguments: [
        "name,url,username,password,note\nSpotify,https://accounts.spotify.com/,ada@example.org,secret,\n",
        "folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n,,login,Spotify,,,0,\"https://spotify.com,androidapp://com.spotify\",ada@example.org,secret,\n",
        "\u{FEFF}Title,URL,Username,Password,Notes,OTPAuth\nSpotify,https://www.spotify.com/,ada@example.org,secret,\"line one\nline \"\"two\"\"\",\n",
        "Title;Url;Username;Password\r\nSpotify;spotify.com;ada@example.org;secret\r\n",
        "\"url\",\"username\",\"password\",\"httpRealm\"\n\"https://spotify.com\",\"ada@example.org\",\"se,cret\",\n",
    ])
    func readsTheCommonFormats(csv: String) throws {
        #expect(try PasswordExport.accounts(from: Data(csv.utf8)) == [.init(domain: "spotify.com", emails: ["ada@example.org"])])
    }

    @Test func joinsLoginsWithOneCompany() throws {
        let csv = "url,username\nhttps://a.example.org,ada\nhttps://b.example.org,ada@example.net\nhttps://example.org,bob@example.net\nhttps://other.org,\n"
        #expect(try PasswordExport.accounts(from: Data(csv.utf8)) == [
            .init(domain: "example.org", emails: ["ada@example.net", "bob@example.net"], userName: "ada"), .init(domain: "other.org", emails: []),
        ])
    }

    @Test func saysWhenAFileIsSomethingElse() {
        #expect(throws: PasswordExport.ImportError.notAnExport) { try PasswordExport.accounts(from: Data("a,b\n1,2\n".utf8)) }
        #expect(throws: PasswordExport.ImportError.notAnExport) { try PasswordExport.accounts(from: Data()) }
    }
}

struct PrivacyContactFinderTests {
    @Test func followsTheLinkToThePrivacyNotice() async throws {
        let pages = [
            "https://shop.org/": #"<a href="https://other.org/privacy">Partner</a> <a class="x" href="/de/datenschutz#top">Daten&shy;schutz</a> info@shop.org logo@2x.png"#,
            "https://shop.org/de/datenschutz": #"<a href="mailto:datenschutz%40shop.org">Mail</a>, dpo (at) lawyers.org, poststelle@lda.bayern.de"#,
        ]
        let finder = PrivacyContactFinder { url in
            guard let html = pages[url.absoluteString] else { throw URLError(.badServerResponse) }
            return html
        }
        let contacts = try await finder.contacts(for: "shop.org")
        #expect(contacts.map(\.email) == ["datenschutz@shop.org", "dpo@lawyers.org", "info@shop.org"])
        #expect(contacts.first?.page.absoluteString == "https://shop.org/de/datenschutz")
    }
}
