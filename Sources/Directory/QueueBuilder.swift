import Foundation
import Model

/// Turns what was found into entries of the removal queue, with the safe defaults.
public struct QueueBuilder: Sendable {
    public var directory: CompanyDirectory
    public var country: String

    public init(directory: CompanyDirectory = .bundled, country: String) {
        self.directory = directory
        self.country = country
    }

    public func item(for company: DirectoryCompany, source: QueueItem.Source, accountEmails: [String] = [], now: Date) -> QueueItem {
        QueueItem(
            companyName: company.displayName,
            domain: company.domains.first ?? "",
            contactEmail: company.email,
            webForm: company.webForm.flatMap(URL.init),
            directoryID: company.id,
            source: source,
            accountEmails: accountEmails,
            language: company.letterLanguage,
            mark: company.isSensitive ? .keep : .undecided,
            isSensitive: company.isSensitive,
            addedAt: now
        )
    }

    /// A domain the directory may not know: then the contact is still open.
    public func item(forDomain domain: String, name: String? = nil, source: QueueItem.Source, accountEmails: [String] = [], now: Date) -> QueueItem {
        let registrable = DomainName.registrable(domain)
        if let company = directory.company(domain: registrable, country: country) {
            var item = item(for: company, source: source, accountEmails: accountEmails, now: now)
            item.domain = registrable
            return item
        }
        return QueueItem(
            companyName: name.flatMap { $0.isEmpty ? nil : $0 } ?? registrable,
            domain: registrable,
            source: source,
            accountEmails: accountEmails,
            addedAt: now
        )
    }

    /// One entry per company for a password export.
    public func items(for accounts: [PasswordExport.Account], now: Date) -> [QueueItem] {
        accounts.map { account in
            var item = item(forDomain: account.domain, source: .passwordExport, accountEmails: account.emails, now: now)
            item.customerNumber = account.userName
            return item
        }
    }

    /// Adds entries to a queue. A company that is already there isn't added again, but keeps the
    /// person's choice and learns new addresses.
    public static func merge(_ new: [QueueItem], into queue: [QueueItem]) -> [QueueItem] {
        var result = queue
        for item in new {
            let index = result.firstIndex { existing in
                if let id = item.directoryID, existing.directoryID == id { return true }
                return !item.domain.isEmpty && existing.domain == item.domain
            }
            guard let index else { result.append(item); continue }
            for email in item.accountEmails where !result[index].accountEmails.contains(where: { $0.caseInsensitiveCompare(email) == .orderedSame }) {
                result[index].accountEmails.append(email)
            }
            result[index].customerNumber = result[index].customerNumber ?? item.customerNumber
            // Filing a mail says "remove me", unless a choice is made already.
            if item.source == .filedMail, result[index].mark == .undecided { result[index].mark = item.mark }
            result[index].filedSubject = result[index].filedSubject ?? item.filedSubject
            // The two belong together: an address only reaches its own mailbox.
            if result[index].mailboxID == nil {
                result[index].deliveredTo = item.deliveredTo
                result[index].mailboxID = item.mailboxID
            }
        }
        return result
    }
}
