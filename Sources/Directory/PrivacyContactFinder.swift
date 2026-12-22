import Foundation

/// Finds the privacy contact of a company the directory doesn't know, from the company's own site. The
/// person confirms what it finds before anything is sent.
public struct PrivacyContactFinder: Sendable {
    /// Loads a page's HTML. The app's loader keeps no cookies.
    public typealias Loader = @Sendable (URL) async throws -> String

    public struct Contact: Hashable, Sendable {
        public var email: String
        /// The page it's on, so the person can look.
        public var page: URL

        public init(email: String, page: URL) {
            self.email = email
            self.page = page
        }
    }

    private let load: Loader

    public init(load: @escaping Loader) { self.load = load }

    /// The likely contacts, best first.
    public func contacts(for domain: String) async throws -> [Contact] {
        var home: (url: URL, html: String)?
        var failure: (any Error)?
        for host in [domain, "www.\(domain)"] {
            guard let url = URL(string: "https://\(host)/") else { continue }
            do {
                home = (url, try await load(url))
                break
            } catch { failure = error }
        }
        guard let home else { throw failure ?? URLError(.badURL) }

        var pages: [(URL, String)] = []
        for link in Self.privacyLinks(in: home.html, base: home.url).prefix(3) {
            if let html = try? await load(link) { pages.append((link, html)) }
        }
        pages.append(home)
        var best: [String: (score: Int, page: URL)] = [:]
        for (page, html) in pages {
            for email in Self.emails(in: html) {
                var score = Self.score(email, domain: domain)
                if score > 0, page != home.url { score += 2 }
                if score > best[email]?.score ?? 0 { best[email] = (score, page) }
            }
        }
        return best.sorted { ($0.value.score, $1.key) > ($1.value.score, $0.key) }
            .map { Contact(email: $0.key, page: $0.value.page) }
    }

    private static let privacyWords = [
        "datenschutz", "privacy", "confidentialite", "vie-privee", "donnees-personnelles", "privacidad", "privacidade", "riservatezza",
        "prywatnosc", "integritet", "persondata", "privatliv", "tietosuoja", "gdpr", "dsgvo",
    ]

    /// The site's links to its privacy notice, best first.
    static func privacyLinks(in html: String, base: URL) -> [URL] {
        var scored: [URL: Int] = [:]
        for match in html.matches(of: /(?is)<a\b[^>]*?href\s*=\s*["']([^"']+)["'][^>]*>(.*?)<\/a>/) {
            guard let url = URL(string: String(match.1).replacingOccurrences(of: "&amp;", with: "&"), relativeTo: base)?.absoluteURL,
                  url.scheme == "https" || url.scheme == "http" else { continue }
            // Another site's notice isn't this company's.
            guard let host = url.host(), DomainName.registrable(host) == DomainName.registrable(base.host() ?? "") else { continue }
            let address = fold(url.path()), label = fold(String(match.2))
            let score = (privacyWords.contains { address.contains($0) } ? 2 : 0) + (privacyWords.contains { label.contains($0) } ? 1 : 0)
            guard score > 0, var secure = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
            secure.scheme = "https"
            secure.fragment = nil
            if let link = secure.url { scored[link] = max(scored[link] ?? 0, score) }
        }
        return scored.sorted { ($0.value, $1.key.absoluteString) > ($1.value, $0.key.absoluteString) }.map(\.key)
    }

    /// The mail addresses on a page, also those written as `privacy (at) example.com`.
    static func emails(in html: String) -> [String] {
        let text = html.replacingOccurrences(of: "&#64;", with: "@").replacingOccurrences(of: "%40", with: "@")
            .replacingOccurrences(of: "&#46;", with: ".")
            .replacingOccurrences(of: #"\s*[\(\[]\s*(at|ät)\s*[\)\]]\s*"#, with: "@", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*[\(\[]\s*(dot|punkt)\s*[\)\]]\s*"#, with: ".", options: [.regularExpression, .caseInsensitive])
        var seen: Set<String> = []
        return text.matches(of: /[A-Za-z0-9._+-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}/).compactMap { match in
            let email = String(match.0).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".-+"))
            // File names such as logo@2x.png look like addresses.
            guard !email.hasSuffix(".png"), !email.hasSuffix(".jpg"), !email.hasSuffix(".svg"), !email.hasSuffix(".webp"),
                  seen.insert(email).inserted else { return nil }
            return email
        }
    }

    static func score(_ email: String, domain: String) -> Int {
        let parts = email.split(separator: "@")
        guard parts.count == 2 else { return 0 }
        let name = String(parts[0])
        var score = 0
        if ["privacy", "datenschutz", "dataprotection", "data-protection", "data.protection", "gdpr", "dsgvo", "privacidad", "rgpd"].contains(where: name.contains) { score += 10 }
        else if ["dpo", "dsb", "dpd"].contains(where: { name == $0 || name.hasPrefix("\($0)-") || name.hasPrefix("\($0).") }) { score += 9 }
        else if ["info", "kontakt", "contact", "support", "service", "hello", "legal"].contains(name) { score += 3 }
        // An outside data protection officer has another domain, so that alone doesn't rule one out.
        let ownDomain = DomainName.registrable(String(parts[1])) == DomainName.registrable(domain)
        if ownDomain { score += 4 }
        // The authority's address is in every privacy notice.
        if !ownDomain, ["poststelle", "mailbox", "post"].contains(name) || parts[1].contains("bund.de") || parts[1].contains("datenschutz-") { return 0 }
        return ownDomain || score >= 9 ? score : 0
    }

    private static func fold(_ text: String) -> String {
        (text.removingPercentEncoding ?? text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
    }
}
