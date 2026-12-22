@testable import Engine
import Foundation
import Model
import Testing

struct SenderTests {
    private func account(_ address: String) -> MailAccount {
        let server = MailAccount.Server(host: "x", port: 1, security: .tls, username: address)
        return MailAccount(address: address, incoming: server, outgoing: server, savesSentMail: true)
    }

    private func item(_ emails: [String] = [], source: QueueItem.Source = .passwordExport) -> QueueItem {
        QueueItem(companyName: "Shop", domain: "shop.example", source: source, accountEmails: emails, addedAt: .now)
    }

    @Test func aSavedLoginWinsOverTheDefault() throws {
        let accounts = [account("ada@example.org"), account("ada@work.example")]
        let settings = AppSettings(defaultAddress: "ada@example.org")
        let alias = try #require(RequestSender(for: item(["shop@ada.example", "old@ada.example"]), accounts: accounts, settings: settings))
        #expect(alias.address == "shop@ada.example" && alias.listed == ["shop@ada.example", "old@ada.example"] && alias.alias != nil)
        let mailbox = try #require(RequestSender(for: item(["Ada@Work.example"]), accounts: accounts, settings: settings))
        #expect(mailbox.account == accounts[1] && mailbox.alias == nil)
        let standard = try #require(RequestSender(for: item(), accounts: accounts, settings: settings))
        #expect(standard.address == "ada@example.org" && standard.listed == ["ada@example.org"])
    }

    @Test func thePersonsChoiceIsTheOnlyAddressNamed() throws {
        var item = item(["shop@ada.example"])
        item.chosenAddress = "ada@example.org"
        let sender = try #require(RequestSender(for: item, accounts: [account("ada@example.org")], settings: .init()))
        #expect(sender.listed == ["ada@example.org"] && sender.address == "ada@example.org")
    }

    @Test func anAddressOfAnotherProviderIsNamedButNotUsed() throws {
        let sender = try #require(RequestSender(for: item(["ada@gmail.com"]), accounts: [account("ada@example.org")], settings: .init()))
        #expect(sender.named == "ada@gmail.com" && sender.address == "ada@example.org" && sender.alias == nil)
    }

    @Test(arguments: [
        ("ada+shop@gmail.com", "ada@gmail.com", true),
        ("bob@gmail.com", "ada@gmail.com", false),
        ("other@gmx.de", "ada@gmx.net", true),
        ("ada@yahoo.com", "ada@gmail.com", false),
        ("shop@ada.example", "ada@gmail.com", true),
    ])
    func knowsWhatAMailboxCanSendAs(address: String, mailbox: String, isPossible: Bool) {
        #expect(RequestSender.canSend(as: address, from: account(mailbox)) == isPossible)
    }

    @Test func offersEachAddressOnce() {
        var item = item(["shop@ada.example"], source: .filedMail)
        item.deliveredTo = "shop@ada.example"
        item.chosenAddress = "new@ada.example"
        let options = RequestSender.options(for: item, accounts: [account("ada@example.org")], settings: .init())
        #expect(options.map(\.origin) == [.filedMail, .standard, .typed])
    }

    @Test func aModelCantMakeUpAQuote() {
        let text = "Hello Alex,\n\nplease send us a copy of your ID card,\nfront and back. Thanks"
        let real = ReplyReading(kind: .asksForIdentity, quote: "please send us a copy of your ID card, front and back.", highlight: "a copy of your ID card").verified(in: text)
        #expect(real.quote != nil && real.highlight != nil)
        let madeUp = ReplyReading(kind: .confirmed, quote: "We erased everything about you.", highlight: "erased").verified(in: text)
        #expect(madeUp == ReplyReading(kind: .confirmed))
        #expect(ReplyReading.opening(of: text) == "please send us a copy of your ID card, front and back. Thanks")
        #expect(ReplyReading.opening(of: "Hi\n\n" + String(repeating: "word ", count: 100))?.hasSuffix("word…") == true)
    }
}
