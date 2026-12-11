# Privacy and data flows

PingMe runs on your Mac. It has no centralized backend, telemetry, or subscription. You provide credentials and choose whether to enable optional external providers. Those services have their own policies and may charge for usage.

| Service | Information exchanged |
| --- | --- |
| Google | OAuth authorization and token requests, inbox search, message reads, and account identity. PingMe requests `gmail.readonly`. The scope can read mailbox resources beyond the inbox query used by PingMe, but does not grant write access. |
| Ollama | Your active rule IDs and conditions, sender, subject, and up to 12,000 characters of available body text go to the configured loopback server. PingMe rejects known cloud model aliases. Use a trusted local daemon and disable its cloud features. |
| OpenAI | The same classification input goes to OpenAI only after you select it and explicitly enable cloud classification. An API key authenticates the request and is kept out of the classification prompt. There is no cloud fallback. |
| Twilio | When enabled, Twilio receives the configured sender and destination numbers and a generic notification. Email excerpts, subjects, and rule names are excluded. |
| macOS notifications | macOS manages authorization and visibility. Use PingMe's privacy controls to hide subject and rule-name previews. Also review system lock-screen and Focus settings. |

Attachments are excluded from classification. Google describes the Gmail scope as restricted. [Google Gmail scopes](https://developers.google.com/workspace/gmail/api/auth/scopes)

## On this Mac

The native app stores imported Google OAuth material, Gmail refresh tokens, OpenAI keys, and Twilio credentials in Keychain. Preferences, personal rules, scan progress, and recent Activity are stored under `~/Library/Application Support/PingMe`. Activity can contain email subjects and matched rule names even when notification previews are off. Protect local files and backups accordingly.

Verified excerpts and deadlines are retained only if you opt in. Turning retention off removes those details from readable inbox history files. If cleanup fails, PingMe reports an error and retries on launch with retention off. Earlier backups and already delivered notifications are outside that cleanup.

## Disconnect or remove data

Disconnect Gmail in PingMe to remove its saved account token. Revoke access in your Google Account to invalidate Google's authorization. For OpenAI and Twilio, disable their use and revoke or rotate the credentials through the provider; remove any saved PingMe credentials from Keychain if needed. Delete imported source downloads separately when you no longer need them. To erase settings, rules, and Activity, quit PingMe and remove its Application Support directory. Removing the app bundle alone leaves Keychain and application data in place.
