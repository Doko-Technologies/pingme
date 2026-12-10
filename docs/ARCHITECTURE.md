# PingMe architecture

PingMe is a native macOS email notification assistant from Doko Technologies. Users bring their own credentials and define notification rules in natural language. Rules, scan state, and credentials live on the Mac. The app connects directly to the chosen providers. PingMe has no central backend, telemetry, or subscription.

The current app uses Gmail, Ollama or OpenAI, macOS notifications, and optional Twilio SMS. New installations default to Ollama. Existing settings retain the OpenAI choice and explicit consent. A configured model and delivery channel are required for monitoring. SMS requires separate opt-in and configured credentials. The app uses only the selected AI provider.

## Current implementation

| Path | Responsibility |
| --- | --- |
| [Package.swift](../Package.swift) | A dependency-free Swift package containing one core target and one native executable target, with macOS 14 as the deployment minimum. |
| [Sources/PingMeCore](../Sources/PingMeCore) | Foundation-based email excerpts, provider interfaces, provider eligibility, scan state, monitoring engine, and Google desktop JSON validation. |
| [mac/PingMeApp.swift](../mac/PingMeApp.swift) | Existing SwiftUI Rules, Activity, and Settings views, file importer, and AppKit lifecycle and foreground notification hooks. |
| [mac/Watcher.swift](../mac/Watcher.swift) | UI state and provider composition, sign-in, token refresh, login items, notification permission, polling, and configuration revision checks. |
| [mac/Providers](../mac/Providers) | Google browser OAuth and Gmail REST parsing, Ollama native REST, OpenAI Responses API, native notifications, Twilio REST, and ephemeral HTTP transport. |
| [mac/Storage](../mac/Storage) | Keychain access, configuration migration, and atomic local preferences and scan state. |
| [Tests](../Tests) | Synthetic core and adapter tests. |
| [mac/build.sh](../mac/build.sh) and [.github/workflows/macos.yml](../.github/workflows/macos.yml) | Development bundle build and credential-free macOS CI checks. |
| [pingme.py](../pingme.py) and [requirements.txt](../requirements.txt) | Independent legacy CLI retained for reference. It keeps a separate plaintext token file and control flow. |

## Provider interfaces and scan behavior

The app injects providers into the core engine through three protocols.

- `EmailProvider` pages message IDs and returns a bounded `EmailExcerpt` containing sender, subject, and plain text. A missing message can be skipped when it disappears between listing and fetching.
- `AIProvider` evaluates an excerpt against the current natural-language rules. Both adapters separate email data from classification instructions and validate the JSON rule numbers against the active rules. Ollama requests a JSON schema and can retry in JSON mode with the same model when the schema request is rejected.
- `NotificationProvider` submits an alert for a message and declares its channel. The coordinator records successful submissions per channel. Native alerts show the subject. Twilio uses the configured destination and generic SMS text.

The watcher serializes its worker tasks and snapshots the account and providers before each scan. The core uses account-scoped checkpoints, preserves the first-run ten-minute lookback and overlap, deduplicates classified IDs, and writes pending alerts before trying delivery. It accepts legacy desktop and SMS pending flags and saves generalized channel IDs on the next write. A classification error ends classification for that scan, leaves the failed message and checkpoint eligible for retry, and still permits already queued delivery. The watcher reports the provider error in the dashboard and backs off to five minutes, or keeps the configured polling interval if it is longer. Changing provider preferences cancels the old worker, waits for it to stop, and starts with the new selection. Pending channels are retried on subsequent scans, and confirmed channels are excluded. Cancellation and revision checks protect subsequent work after settings changes. A crash or timeout after a provider accepts a send can still produce a duplicate before the confirmation reaches disk. Twilio submission means provider acceptance.

## Credential and data boundaries

- The runtime file picker accepts the Google Desktop OAuth JSON shape and bounds the import size. The app uses fixed Google OAuth endpoints. Browser sign-in uses loopback, PKCE, and state validation. The Gmail scope is read-only. [Google desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app)
- The existing macOS Keychain item holds the Google desktop client, refresh token, connected account address, OpenAI key, and Twilio credentials. Access tokens remain in memory. Non-sensitive preferences, including the polling interval, save immediately to `~/Library/Application Support/PingMe/settings.json`. Credential edits are saved separately to Keychain. macOS ServiceManagement owns actual launch-at-login registration, and PingMe records the selected preference after successful registration or removal. SwiftUI receives credential presence and account status rather than restoring saved secrets into editable fields.
- The app reads legacy OAuth settings and the existing Keychain item. It writes the client to Keychain, reads back and verifies the expected record, and atomically replaces settings with the preference-only encoding. A mismatch or failed verification preserves the legacy file. A retry after an interrupted settings write reuses the verified Keychain record. Explicit legacy SMS consent is preserved. Existing explicit OpenAI consent is preserved. A previously saved key alone does not enable cloud inference.
- Original OAuth downloads, old app bundles built with embedded credentials, legacy CLI state, and backups are outside the native migration. Disconnect removes the local account token. Remote access revocation remains available through the Google Account.
- Ollama uses a URLSession restricted by the adapter to loopback endpoints, with direct transport and redirects blocked. Discovery filters known cloud model names and remote metadata. Before sending email text, PingMe checks model details for remote aliases. Use a trusted Ollama daemon with cloud features disabled. A local proxy or a modified daemon can still forward prompts independently. [Ollama discovery](https://docs.ollama.com/api/tags) and [Ollama cloud settings](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features)
- With consent, OpenAI receives rules, sender and subject, and up to 12,000 characters of email body text. Attachment bodies are excluded, responses request `store: false`, and the configured OpenAI key is used only in the authorization header. Treat user rules and email excerpts as potentially sensitive data. The classifier result cannot choose recipients, alter credentials, or invoke actions. It can still classify a misleading email incorrectly.
- Twilio receives the configured numbers and a generic message. Subjects remain in local Activity and may appear in macOS previews. Local state stores message IDs and recent matches.

## Build and tests

Run `./mac/build.sh` on macOS with a Swift 5.9-or-newer Apple toolchain. SwiftPM builds the native executable for the Mac running the build. The script packages it with the Info.plist and starter rules only, signs ad hoc by default, and verifies the signature before installing the output at `dist/PingMe.app`. It restores the previous bundle if promotion fails. Public downloads still need a separate Developer ID, hardened runtime, notarization, and stapling workflow. [Apple notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

With Swift 6 or newer, run `xcrun swift test --build-system native --disable-xctest` for the core and adapter suites. The macOS workflow runs tests and builds with a synthetic root OAuth file present, then verifies the signature and resource allowlist. Tests exercise synthetic email matching, partial delivery failure, restart deduplication, and Keychain migration behavior through fake storage functions. Mocked HTTP tests cover local model discovery, structured output and JSON mode, malformed and out-of-range responses, transport failures, missing models, cloud consent, and switching without fallback. Native notification permissions, login items, and actual Keychain behavior need a controlled macOS smoke test.

## Files that stay local

- OAuth downloads, refresh and access tokens, API keys, local environment files, Keychain exports, signing private keys, and notarization credentials.
- PingMe Application Support copies, personal rules, real email fixtures, logs, crash dumps, screenshots with private data, and local databases or sidecars.
- Compiled bundles and packaging outputs, SwiftPM and Xcode caches, Finder metadata, and legacy CLI caches.

The [.gitignore](../.gitignore) covers common paths and filename patterns. The public `rules.json` contains starter examples. Use synthetic data in tests and review staged files for credential formats before publication. Ignore rules cannot remove material already added to Git history.
