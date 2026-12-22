import Foundation

/// The company a request goes to, as it was when the request was written. A case keeps its own copy,
/// so a later change to the directory never rewrites what was sent.
public struct CompanyContact: Codable, Hashable, Sendable {
    public var name: String
    /// The site the account is with, such as `spotify.com`.
    public var domain: String
    /// Where privacy requests go.
    public var email: String
    /// The record's ID in the company directory, when the contact came from there.
    public var directoryID: String?

    public init(name: String, domain: String, email: String, directoryID: String? = nil) {
        self.name = name
        self.domain = domain
        self.email = email
        self.directoryID = directoryID
    }

    /// The domains mail from this company is expected to come from.
    public var mailDomains: Set<String> {
        var domains: Set<String> = []
        if !domain.isEmpty { domains.insert(domain.lowercased()) }
        if let host = email.split(separator: "@").last, email.contains("@") {
            domains.insert(host.lowercased())
        }
        return domains
    }
}

/// The right a request invokes.
public enum PrivacyRight: String, Codable, CaseIterable, Sendable {
    /// Article 17 GDPR.
    case erasure
    /// Article 15 GDPR.
    case access
}

/// The languages letters are written in.
public enum LetterLanguage: String, Codable, CaseIterable, Sendable {
    case english = "en"
    case german = "de"
}

/// What a company needs to find the person.
public struct Requester: Codable, Hashable, Sendable {
    public var fullName: String
    /// The addresses the person used with this company.
    public var accountEmails: [String]
    public var customerNumber: String?

    public init(fullName: String, accountEmails: [String], customerNumber: String? = nil) {
        self.fullName = fullName
        self.accountEmails = accountEmails
        self.customerNumber = customerNumber
    }
}
