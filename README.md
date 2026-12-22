# YAM — Yet Another Mail

YAM is a minimalist email client for macOS. Its three-column SwiftUI interface uses Liquid Glass and puts folders, messages, and the reading pane side by side. A small Python module handles IMAP, SMTP, and MIME using only the standard library.

Version 0.1 is a local development build. The interface is currently in Russian.

## Build and run

You need macOS 26 or later, Xcode 26 or later, and a working `/usr/bin/python3`.

```sh
./build.sh
open build/YAM.app
```

The build script signs the app locally. You can build it without a developer certificate. After a rebuild, macOS may ask you to grant Keychain access again.

## Try the demo

On first launch, YAM opens a sample inbox. You can read, search, flag, and move messages without connecting an account. Sending is disabled, and changes disappear when you quit.

To connect a mailbox, click **Add Account** in the lower-left corner. Use the menu above the folder list to switch accounts or disconnect one.

## Connect an account

### iCloud Mail

Use your primary iCloud Mail address and an [app-specific password](https://support.apple.com/en-us/102525). If you need a custom username, choose **Other** and enter the server settings manually.

### Gmail

Use your Gmail address and a [Google app password](https://support.google.com/mail/answer/185833). App passwords require 2-Step Verification and may be unavailable for some accounts. YAM does not yet support Google OAuth.

### Outlook.com

1. [Enable IMAP in Outlook.com](https://support.microsoft.com/en-us/office/pop-imap-and-smtp-settings-for-outlook-com-d088b986-291d-42b8-9564-9c414e2aa040).
2. Register an application in Microsoft Entra that accepts both organizational and personal Microsoft accounts.
3. Enable **Allow public client flows**.
4. Add the delegated Office 365 Exchange Online permissions [IMAP.AccessAsUser.All and SMTP.Send](https://learn.microsoft.com/en-us/exchange/client-developer/legacy-protocols/how-to-authenticate-an-imap-pop-smtp-application-by-using-oauth).
5. Enter the **Application (client) ID** in YAM and complete the device code sign-in in your browser.

You do not need a client secret. Your organization may restrict SMTP AUTH or device code sign-in.

### Other IMAP and SMTP providers

Use IMAP over TLS, usually on port 993. For SMTP, YAM uses implicit TLS on port 465 and requires STARTTLS on other ports. You can use different usernames for IMAP and SMTP, but both must share a password.

If your provider automatically saves outgoing messages, turn off **Save a copy in Sent** to avoid duplicates.

## Account data

YAM checks IMAP when you add an account. It connects to SMTP when you send a message. For your first test, send a message to yourself.

YAM stores passwords or refresh tokens in macOS Keychain and saves email addresses and server settings in UserDefaults. Disconnecting an account removes its local credentials. To revoke OAuth access, use your Microsoft account settings.

## Working with mail

| Shortcut | Action |
| --- | --- |
| ⌘N | Compose a message |
| ⌘Enter | Send |
| ⌘R | Reply |
| ⇧⌘R | Refresh the mailbox |

- Separate multiple recipients with commas.
- YAM refreshes the active folder every two minutes. It loads the latest 60 message headers first. Use **Load More** to fetch older headers.
- Search covers data already loaded in the current folder. Opening a message downloads its contents and attachments and marks it as read.
- Moving a message to Trash, Archive, or another folder changes its location on the server. YAM has no permanent delete action.
- Save attachments manually from the reading pane. You can attach up to 20 MB of files per outgoing message.

## Current limitations

YAM displays HTML email as plain text and skips remote images. It has no offline database, background notifications, or draft saving. **Closing the compose window discards the message.**

## Run the tests

```sh
/usr/bin/python3 -B -m unittest discover -s Tests -v
```

The tests use local MIME samples and mock mail servers. No email account is required.
