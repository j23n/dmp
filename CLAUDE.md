@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md

# Deletemeplease

Guidance for engineers and AI sessions working in this repository, after the shared j23n rules above. [README.md](README.md) says what the app does and what isn't built yet.

## Build and test

```sh
make test            # the package's tests (macOS and Linux)
make test-mail       # the whole flow against a local mail server (needs dovecot-imapd)
make check-strings   # every text in the app has a German translation
make website         # the website, in .build/website
make build           # the app for the iOS Simulator and the Mac (a Mac only)
make test-app        # the app's own tests (a Mac only)
```

- `make test-mail` starts Dovecot and `tools/mail-server/smtp.py` on localhost with a fresh mailbox. The tests in `MailServerTests` are skipped without it.
- **`App/` builds only on a Mac.** Say so when a change there couldn't be compiled.
- `-demo` as a launch argument shows made-up cases, in Debug builds only.

## Module map

| Module | What it is | Depends on |
| --- | --- | --- |
| `Model` | Queue items, cases and their mails, the settings; the deadlines (`DeadlineRules`) and what a case needs next (`NextStep`) | (none) |
| `Mail` | IMAP, SMTP and MIME, written by hand. Everything talks to a `ByteStream`; `NetworkByteStream` is the only Apple-only file | Model |
| `Directory` | The shipped company directory and authorities, domain names, password exports, and finding a privacy contact on a web page | Model |
| `Letters` | Every letter in English and German, and the complaint | Model |
| `Storage` | The library folder: plain JSON files, and the original of each mail as `.eml` | Model |
| `Engine` | `RequestCenter`, which the app talks to: queue, sending, checking the mailbox, matching replies, the watched folder, filing | all of the above |
| `App/` | The SwiftUI app: screens, keychain, on-device model, notifications, the PDF | all of the above |

Dependencies only point the way the table says. The library modules use Foundation only and have no third-party dependencies.

## Website

`website/` holds the pages, the style and the script of the site on GitHub Pages, and `tools/build-website.py` builds it with a page for each company. `.github/workflows/website.yml` deploys it from `main`.

- **The companies and the letter come from the app:** `Sources/Directory/Resources` and the erasure request in `Sources/Letters`. A change to that request can stop the build, which then says what it no longer finds.
- **The site keeps the app's promises:** no cookies, analytics or anything loaded from another address. The `Content-Security-Policy` in `website/pages/layout.html` enforces that. Say on the privacy page what changes when that changes.
- **Say only what's true today.** Real companies get no made-up numbers or experiences. The made-up ones are labeled as an example.
- **The landing page's screens** are in `website/assets/screens`: screenshots of the app with its made-up cases, the iPhone's at 804 × 1748 pixels and the Mac's window at 2200 × 1520. Replace them when those screens change, and check the alt texts in `website/pages/index.html`.
- `website/settings.json` holds what only the owner can fill in: the TestFlight link, the waitlist's form and the imprint. The site leaves out whatever is empty.

## Rules the app promises people

- **Nothing leaves the device except through the person's own mailbox.** The one exception is loading a company's own website to find its privacy contact, which the person starts. Debug builds also send the feedback someone writes in them (README.md, "Feedback"). Add no server, analytics or cloud model.
- **Nothing is sent without approval.** Every letter comes from a fixed template that the person sees first. The on-device model only says what kind of reply a company sent, and the person can change it.
- **Never delete mail.** Unless `MailAccount.filingFolder` is set, the app only reads the mailbox, adds sent mail to the Sent folder, and creates the watched folder when asked.
- **Never show a company more than it knows.** A request goes out from the address the company's mail arrived at (`QueueItem.deliveredTo`), even when that's an alias. If the provider refuses the alias, only the person can switch to the mailbox's own address (`sendFromMailboxAddress`).
- **Never send a request twice by accident.** A mail whose connection broke while sending stays `sending` until the person decides (`resolveSending`).
- **Check the mailbox before saying a company is late.** `NextStep` asks for a check after the deadline, so a reply that is already there counts.
- **Never fall back to an unencrypted connection.**
- **Passwords are only in the keychain,** never in the library folder, an export or a log.

## Texts

- The source language is English. A new text needs its German translation in `App/Resources/Localizable.xcstrings`; German uses "du" in the app and "Sie" in letters.
- Tests, previews and examples use made-up people and `example.org` addresses only.
