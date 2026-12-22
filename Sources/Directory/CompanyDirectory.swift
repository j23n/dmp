import Foundation
import Model

/// A company of the directory, from the datarequests.org data (tools/build-directory.py).
public struct DirectoryCompany: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var domains: [String]
    /// Country codes, or `all`.
    public var countries: [String]
    public var categories: [String]
    public var email: String?
    public var webForm: String?
    /// Other names and services the company answers for.
    public var runs: [String]?
    public var language: String?
    public var needsID: Bool?
    /// Set where the categories alone would mislead (tools/build-directory.py).
    public var sensitive: Bool?
    /// How sure the record is: `tested`, `verified`, `imported` or `scraped`.
    public var quality: String
    /// The place in the list of common services, for the ones in it.
    public var starter: Int?

    /// The kinds of company where erasure can do harm: money, health, public bodies, running contracts.
    static let sensitiveCategories: Set<String> = [
        "finance", "insurance", "health", "public body", "school", "utility", "telecommunication",
    ]

    /// Whether erasure can do harm, so the company is kept unless the person chooses otherwise.
    public var isSensitive: Bool {
        sensitive ?? !Self.sensitiveCategories.isDisjoint(with: categories)
    }

    /// The name people know, for a list: `Spotify`, not `Spotify AB`.
    public var displayName: String {
        guard let domain = domains.first, let label = domain.split(separator: ".").first else { return name }
        let words = name.split(separator: " ")
        // The name's first words that together spell the domain.
        var joined = ""
        for (index, word) in words.enumerated() {
            joined += word.lowercased().filter { $0.isLetter || $0.isNumber }
            if joined == label.lowercased().filter({ $0.isLetter || $0.isNumber }) {
                return words[...index].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
            }
        }
        return name
    }

    var letterLanguage: LetterLanguage? { language.flatMap(LetterLanguage.init) }
}

/// The companies the app knows, looked up on the device.
public struct CompanyDirectory: Sendable {
    public let companies: [DirectoryCompany]
    private let byDomain: [String: [Int]]
    private let byID: [String: Int]
    /// Names prepared for searching, in the companies' order.
    private let searchTexts: [String]

    public init(companies: [DirectoryCompany]) {
        self.companies = companies
        var byDomain: [String: [Int]] = [:]
        for (index, company) in companies.enumerated() {
            for domain in company.domains { byDomain[domain, default: []].append(index) }
        }
        self.byDomain = byDomain
        byID = Dictionary(companies.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        searchTexts = companies.map { Self.searchable(([$0.name] + ($0.runs ?? []) + $0.domains).joined(separator: "\n")) }
    }

    public init(data: Data) throws {
        self.init(companies: try JSONDecoder().decode([DirectoryCompany].self, from: data))
    }

    /// The directory that ships with the app.
    public static let bundled: CompanyDirectory = {
        guard let url = Bundle.module.url(forResource: "companies", withExtension: "json"),
              let data = try? Data(contentsOf: url), let directory = try? CompanyDirectory(data: data) else {
            assertionFailure("companies.json is missing or broken")
            return CompanyDirectory(companies: [])
        }
        return directory
    }()

    public func company(id: String) -> DirectoryCompany? { byID[id].map { companies[$0] } }

    /// The company behind a domain. Several branches can share one: the person's country decides.
    public func company(domain: String, country: String) -> DirectoryCompany? {
        let matches = (byDomain[DomainName.registrable(domain)] ?? []).map { companies[$0] }
        return matches.max { rank($0, country) < rank($1, country) }
    }

    /// Companies whose name, brands or domains contain the text, best matches first.
    public func search(_ text: String, country: String, limit: Int = 50) -> [DirectoryCompany] {
        let query = Self.searchable(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard query.count >= 2 else { return [] }
        var hits: [(company: DirectoryCompany, score: Int)] = []
        for (index, candidate) in searchTexts.enumerated() {
            guard let range = candidate.range(of: query) else { continue }
            let company = companies[index]
            var score = rank(company, country)
            if range.lowerBound == candidate.startIndex { score += 100 }
            else if let before = candidate[..<range.lowerBound].last, !before.isLetter { score += 50 }
            hits.append((company, score))
        }
        return hits.sorted { ($0.score, $1.company.name) > ($1.score, $0.company.name) }.prefix(limit).map(\.company)
    }

    /// Common services to tick off.
    public func starterList(country: String) -> [DirectoryCompany] {
        companies.filter { $0.starter != nil && Self.serves($0, country) }.sorted { ($0.starter ?? 0) < ($1.starter ?? 0) }
    }

    private static func serves(_ company: DirectoryCompany, _ country: String) -> Bool {
        company.countries.contains("all") || company.countries.contains(country)
    }

    private func rank(_ company: DirectoryCompany, _ country: String) -> Int {
        var rank = 0
        if company.countries.contains(country) { rank += 20 } else if company.countries.contains("all") { rank += 10 }
        if company.email != nil { rank += 4 }
        rank += ["scraped": 0, "imported": 1, "verified": 2, "tested": 3][company.quality] ?? 0
        return rank
    }

    private static func searchable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
    }
}

/// A data protection authority, where a complaint goes.
public struct Authority: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var countries: [String]
    public var web: String?
    public var form: String?
    public var email: String?

    public static let all: [Authority] = {
        guard let url = Bundle.module.url(forResource: "authorities", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Authority].self, from: data)) ?? []
    }()

    /// The authorities of a country. Germany has one per state.
    public static func of(country: String) -> [Authority] { all.filter { $0.countries.contains(country) } }

    /// Germany's authorities by state, in ISO 3166-2 codes.
    public static let germanStates: [String: Authority.ID] = [
        "BW": "debawueldb", "BY": "debaylda", "BE": "deberlbdi", "BB": "debralda", "HB": "debrelfdi", "HH": "dehmbbfdi",
        "HE": "dehessbdi", "MV": "demvldi", "NI": "dendslfd", "NW": "denrwldi", "RP": "derlpbdi", "SL": "desaarudz",
        "SN": "desaechsdsb", "ST": "desalbd", "SH": "deshuld", "TH": "detlfdi",
    ]

    public static var countries: [String] { Set(all.flatMap(\.countries)).sorted() }
}
