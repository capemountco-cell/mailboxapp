# Mailbox for iPhone, iPad and Mac

SwiftUI apps (iOS 17+, macOS 14+). The Xcode project is generated from `project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen) — don't commit a `.xcodeproj`.

```sh
brew install xcodegen
cd ios && xcodegen generate && open Mailbox.xcodeproj
```

| Folder | What's inside |
| --- | --- |
| `Packages/MailboxCore` | All the mail logic, testable without the app: IMAP/SMTP, MIME parsing, the on-device spam filter, sorting, snooze, and the client for the website's `/api/assist` endpoint. Run `swift test` here. |
| `Shared` | SwiftUI screens used by both apps (theme, list, reading view, compose, settings, privacy). |
| `iOS` | iPhone/iPad app entry and home screen. |
| `macOS` | Mac app: main window and the menu bar panel. |
| `Resources` | Asset catalog (app icon is drawn by `scripts/make_icon.py`). |

## Accounts

Mailbox signs in with IMAP/SMTP and an **app password** (Gmail, iCloud, Yahoo, Fastmail, AOL, Zoho,
or any IMAP server). No Google/Microsoft API keys or OAuth app review needed. Outlook.com/Hotmail
no longer allow app passwords for IMAP, so they aren't supported.

## Smart sorting

The apps call `https://mailboxapp.lovable.app/api/assist` (see `src/routes/api/assist.ts`), which uses
the `ANTHROPIC_API_KEY` secret on the server. If it can't be reached, the apps quietly keep their
on-device results.

## CI

`.github/workflows/apple.yml` runs the core tests, then builds an unsigned `Mailbox.ipa`
(for Sideloadly) and an ad-hoc signed Mac app (zip and drag-to-install DMG), uploaded as workflow artifacts.
