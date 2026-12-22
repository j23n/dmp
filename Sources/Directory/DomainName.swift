import Foundation

/// Domain names as companies own them: `mail.shop.example.co.uk` belongs to `example.co.uk`.
public enum DomainName {
    /// The part someone registered. It knows the common two-level endings such as `co.uk`, not all of
    /// the Public Suffix List, so a rare ending gives a domain that is too short to match anything.
    public static func registrable(_ host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        let ending = labels.suffix(2).joined(separator: ".")
        return labels.suffix(twoLevelSuffixes.contains(ending) ? 3 : 2).joined(separator: ".")
    }

    /// The registrable domain of a web address, with or without `https://`, or nil when it isn't one:
    /// an app's ID, an IP address, a device in the home network.
    public static func registrable(ofAddress address: String) -> String? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.contains("://"), !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") { return nil }
        let withScheme = text.contains("://") ? text : "https://\(text)"
        guard let host = URL(string: withScheme)?.host()?.lowercased(), isPublic(host) else { return nil }
        return registrable(host)
    }

    static func isPublic(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last, last.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return false }
        guard last.contains(where: \.isLetter), !host.contains(":") else { return false }
        return !["local", "localhost", "lan", "home", "internal", "test", "example", "invalid", "arpa", "box"].contains(String(last))
    }

    /// Whether people have mailboxes there. Mail from `gmail.com` says nothing about a company.
    public static func isMailProvider(_ domain: String) -> Bool {
        mailProviders.contains(registrable(domain))
    }

    private static let twoLevelSuffixes = words("two-level-suffixes")
    private static let mailProviders = words("mail-providers")

    private static func words(_ name: String) -> Set<String> {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }
}
