import Model
import Testing
@testable import Deletemeplease

@MainActor
struct SignInFormTests {
    func form(known: MailAccount? = nil) -> SignInForm {
        let form = SignInForm(providerID: nil, known: known)
        form.address = "ada@example.org"
        form.changeServers()
        form.incoming.host = "imap.example.org"
        form.outgoing.host = "smtp.example.org"
        return form
    }

    @Test func theUserNameIsTheAddressUnlessThePersonTypesOne() {
        let form = form()
        #expect(form.account.incoming.username == "ada@example.org")
        form.userName = " ada "
        #expect(form.account.incoming.username == "ada")
        #expect(form.account.outgoing.username == "ada")
        #expect(form.account.address == "ada@example.org")
    }

    @Test func anotherUserNameStartsAtTheBeginningOfTheMailbox() {
        var account = form().account
        account.replyCursors = ["INBOX": .init(validity: 1, next: 5)]
        let form = form(known: account)
        #expect(form.account.replyCursors == account.replyCursors)
        form.userName = "ada"
        #expect(form.account.replyCursors.isEmpty)
        #expect(form.account.id == account.id)
    }
}
