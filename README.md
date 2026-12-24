# Deletemeplease

An app for iPhone, iPad and Mac that gets your data out of companies you no longer use. It sends GDPR requests from your own mailbox and tracks the replies until each company has settled yours. *Deletemeplease* is a working title.

- **Find companies.** Pick from a list of common services, import a password export, or move a company's mail into a watched folder in any mail program. The company is then in your queue.
- **Send.** The app writes an erasure request (Article 17) or an access request (Article 15) in English or German. You read and approve it. It names the address the company knows, taken from its mail or your saved login, and goes out from it even if that's an alias. You can change the address and the language for each company.
- **Track.** The app finds the replies in your mailbox, keeps a copy of each, and counts the deadline.
- **Follow up.** It drafts answers to the usual replies, then a reminder, a final notice and a complaint to your data protection authority. You approve each one.
- **It stays with you.** Your mail, your password and your cases are on your device. The app encrypts its files with a key in the keychain. There is no server.

The app changes nothing in your mailbox except adding what it sent to the Sent folder. Moving replies out of the inbox is off until you turn it on. It never deletes mail.

**Status: first version.** It builds for the iPhone, iPad and Mac, and its tests take a request through its whole course against a real IMAP server. It has also been tried with a real mailbox. The app isn't on TestFlight or in the App Store yet.

Not built yet:

- Sign-in with Google or Microsoft. Gmail works with an app password. Any other provider works with its IMAP and SMTP servers, on any port, with SSL/TLS or STARTTLS. Outlook.com doesn't work at all, because it takes no passwords.
- iCloud sync. Cases live on one device. *Export everything* in the settings saves a readable copy, and *Import an export* brings its cases to another device.
- Public holidays that not every EU country has. Deadlines skip weekends, 25 December and 1 January.
- A final app icon, and payment.

## Getting started

You need a Mac with Xcode 26 and XcodeGen (`brew install xcodegen`). To run the app on your own devices, also put your Apple Developer team into your shell's profile, once per Mac: `export J23N_TEAM=ABCDE12345`.

After a fresh clone, and after every pull:

```sh
git pull
xcodegen
open Deletemeplease.xcodeproj
```

Then build in Xcode. `make` is only for tests and development; `make help` lists its targets.

To look around without a mailbox, tick `-demo` under the scheme's launch arguments: the app then shows made-up cases and sends nothing.

[CLAUDE.md](CLAUDE.md) says how the code is laid out and which rules it follows.

## Releases

Pushing a tag such as `v0.1.0` on a commit on `main` builds the app for the iPhone, iPad and Mac, signs it and uploads it to TestFlight (`.github/workflows/testflight.yml`; [apple-ci's README](https://github.com/j23n/apple-ci#testflight) has the one-time setup). Only the owner can start it. Run it by hand first (Actions › TestFlight › Run workflow): that checks the signing without uploading.

The bundle ID, `com.j23n.deletemeplease`, can't change once the app is in App Store Connect. The icon is a placeholder.

## Feedback

- **Builds run from Xcode** (Debug) have [FeedbackKit](https://github.com/j23n/feedbackkit): shake the iPhone or iPad, take a screenshot, or pick Help › Send Feedback…. The report goes to a private inbox, j23n/feedback. Its screenshot shows only the layout: all text and images are hidden, since most screens show mail.
- **TestFlight builds** (Release) have none of that and send nothing. Testers send feedback through TestFlight, and the inbox imports it from App Store Connect. A tester's TestFlight screenshot isn't redacted, so ask testers to leave out screens with their mail.

## Website

`make website` builds the site into `.build/website`, with a page for each company. To look at it:

```sh
make website
python3 -m http.server -d .build/website
```

A push to `main` that changes the site deploys it to GitHub Pages (`.github/workflows/website.yml`). That needs *Settings › Pages › Source* set to *GitHub Actions* once.

[website/settings.json](website/settings.json) turns parts of the site on:

- `testflight`: the public TestFlight link, `https://testflight.apple.com/join/…`.
- `waitlist`: the form that collects addresses, since GitHub Pages can't store any. `action` is the address the form posts to, `field` the name of its email field (Keila's is `contact[email]`), `service` the service's name, and `privacy` its privacy policy. The service has to send a confirmation mail. The site says that you delete an address when its owner leaves the list, and all of them once the app is out.
- `imprint`: your name, the lines of your postal address, and an email address. They are public, here and on the site.

## Company data

The companies and authorities come from [datenanfragen/data](https://github.com/datenanfragen/data), which is in the public domain (CC0). `tools/build-directory.py` builds the app's copy.

This app helps people exercise their rights. It doesn't give legal advice.

## License

[MPL 2.0](LICENSE). It doesn't cover:

- The companies and authorities in `Sources/Directory/Resources/companies.json` and `authorities.json`. That data is in the public domain ([CC0](https://github.com/datenanfragen/data/blob/master/LICENSE)).
- The website's font, Archivo, in `website/assets/archivo.woff2`. It has the [SIL Open Font License 1.1](website/assets/archivo-license.txt).
