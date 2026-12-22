# Deletemeplease

An app for iPhone, iPad and Mac that gets your data out of companies you no longer use. It sends GDPR requests from your own mailbox and tracks the replies until each company has settled yours. *Deletemeplease* is a working title.

- **Find companies.** Pick from a list of common services, import a password export, or move a company's mail into a watched folder in any mail program. The company is then in your queue.
- **Send.** The app writes an erasure request (Article 17) or an access request (Article 15) in English or German. You read and approve it. It names the address the company knows, taken from its mail or your saved login, and goes out from it even if that's an alias. You can change the address and the language for each company.
- **Track.** The app finds the replies in your mailbox, keeps a copy of each, and counts the deadline.
- **Follow up.** It drafts answers to the usual replies, then a reminder, a final notice and a complaint to your data protection authority. You approve each one.
- **It stays with you.** Your mail, your password and your cases are on your device. There is no server.

The app changes nothing in your mailbox except adding what it sent to the Sent folder. Moving replies out of the inbox is off until you turn it on. It never deletes mail.

**Status: first version, never run on a device.** It builds for the iPhone, iPad and Mac, and its tests pass, including the whole course of a request against a real IMAP server. Nobody has used the app or connected it to a real mailbox yet.

Not built yet:

- Sign-in with Google or Microsoft. Gmail works with an app password. Any other provider works with its IMAP and SMTP servers, on any port, with SSL/TLS or STARTTLS. Outlook.com doesn't work at all, because it takes no passwords.
- iCloud sync. Cases live on one device, and *Export everything* in the settings is the backup.
- Public holidays in deadlines, a final app icon, and payment.

## Getting started

You need a Mac with Xcode 26.

```sh
make bootstrap
open Deletemeplease.xcodeproj
```

To run it on your own devices, set your team first with `make signing TEAM=ABCDE12345`. To look around without a mailbox, tick `-demo` under the scheme's launch arguments: the app then shows made-up cases and sends nothing.

[CLAUDE.md](CLAUDE.md) says how the code is laid out and which rules it follows.

## Releases

Pushing a tag such as `v0.1.0` on a commit on `main` builds the app for the iPhone, iPad and Mac, signs it and uploads it to TestFlight (`.github/workflows/testflight.yml`; [apple-ci's README](https://github.com/j23n/apple-ci#testflight) has the one-time setup). Only the owner can start it. Run it by hand first (Actions › TestFlight › Run workflow): that checks the signing without uploading.

The bundle ID, `com.j23n.deletemeplease`, can't change once the app is in App Store Connect. The icon is a placeholder.

## Feedback

- **Builds run from Xcode** (Debug) have [FeedbackKit](https://github.com/j23n/feedbackkit): shake the iPhone or iPad, take a screenshot, or pick Help › Send Feedback…. The report goes to a private inbox, j23n/feedback. Its screenshot shows only the layout: all text and images are hidden, since most screens show mail.
- **TestFlight builds** (Release) have none of that and send nothing. Testers send feedback through TestFlight, and the inbox imports it from App Store Connect. A tester's TestFlight screenshot isn't redacted, so ask testers to leave out screens with their mail.

## Company data and font

The companies and authorities come from [datenanfragen/data](https://github.com/datenanfragen/data), which is in the public domain (CC0). `tools/build-directory.py` builds the app's copy.

The headlines are set in [Archivo](https://github.com/Omnibus-Type/Archivo), under the SIL Open Font License (`App/Resources/Fonts/Archivo-OFL.txt`).

This app helps people exercise their rights. It doesn't give legal advice.
