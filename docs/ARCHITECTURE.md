# PingMe architecture

PingMe is a native macOS email notification assistant from Doko Technologies. Users bring their own credentials and define notification rules in natural language. Rules, scan state, and credentials live on the Mac. The app connects directly to the chosen providers. PingMe has no central backend, telemetry, or subscription.

The current app uses Gmail, Ollama or OpenAI, macOS notifications, and optional Twilio SMS. New installations default to Ollama. Existing settings retain the OpenAI choice and explicit consent. A configured model and delivery channel are required for monitoring. SMS requires separate opt-in and configured credentials. The app uses only the selected AI provider.

## Current implementation

| Path | Responsibility |
| --- | --- |
| [Package.swift](../Package.swift) | A dependency-free Swift package containing one core target and one native executable target, with macOS 14 as the deployment minimum. |
| [Sources/PingMeCore](../Sources/PingMeCore) | Foundation-based email excerpts, provider interfaces, provider eligibility, scan state, monitoring engine, and Google desktop JSON validation. |
| [mac/PingMeApp.swift](../mac/PingMeApp.swift) | SwiftUI sidebar and Settings, rule editing, file importer, and AppKit lifecycle and foreground notification hooks. |
| [mac/OverviewView.swift](../mac/OverviewView.swift) and [mac/ActivityView.swift](../mac/ActivityView.swift) | Overview, setup checklist, menu bar commands, and searchable Activity. |
| [mac/Watcher.swift](../mac/Watcher.swift) | UI state and provider composition, sign-in, token refresh, login items, notification permission, polling, and configuration revision checks. |
| [mac/Providers](../mac/Providers) | Google browser OAuth and Gmail REST parsing, Ollama native REST, OpenAI Responses API, native notifications, Twilio REST, and ephemeral HTTP transport. |
| [mac/Storage](../mac/Storage) | Keychain access, configuration migration, and atomic local preferences and scan state. |
| [Tests](../Tests) | Synthetic core and adapter tests. |
| [mac/build.sh](../mac/build.sh) and [.github/workflows/macos.yml](../.github/workflows/macos.yml) | Development bundle build and credential-free macOS CI checks. |
| [pingme.py](../pingme.py) and [requirements.txt](../requirements.txt) | Independent legacy CLI retained for reference. It keeps a separate plaintext token file and control flow. |

## Provider interfaces and scan behavior

The app injects providers into the core engine through three protocols.

- `EmailProvider` pages message IDs and returns a bounded `EmailExcerpt` containing sender, subject, and plain text. A missing message can be skipped when it disappears between listing and fetching.
- `AIProvider` completes a shared classification request. System instructions define the contract. The separate input JSON contains enabled rule IDs and conditions plus an untrusted email object. Both adapters request the same response schema and disable automatic truncation on supporting servers. Ollama can retry in JSON mode with the same model. The app refuses complete input over 24,000 encoded bytes and sends every enabled rule below that limit. Model context limits can be smaller.
- `NotificationProvider` submits an alert for a message and declares its channel. The core combines the channel choices of matched rules and limits delivery to globally enabled channels, records one pending entry per channel, and retries only unfinished channels. Native alerts can show the subject and matched rule names for that channel according to Privacy preferences. Twilio uses the configured destination and generic SMS text.

The watcher serializes its worker tasks and snapshots the account and providers before each scan. The core uses account-scoped checkpoints, preserves the first-run ten-minute lookback and overlap, deduplicates classified IDs, and writes pending alerts before trying delivery. It accepts legacy desktop and SMS pending flags and saves generalized channel IDs on the next write. A classification error ends classification for that scan, leaves the failed message and checkpoint eligible for retry, and still permits already queued delivery. The watcher reports the provider error in the dashboard and backs off to five minutes, or keeps the configured polling interval if it is longer. Changing provider preferences cancels the old worker, waits for it to stop, and starts with the new selection. Pending channels are retried on subsequent scans, and confirmed channels are excluded. The watcher records an accepted submission in the latest account state before checking cancellation. At 500 alerts awaiting an active channel, the scan retries pending deliveries and defers further classification without advancing the checkpoint. A crash or timeout after a provider accepts a send can still produce a duplicate before the confirmation reaches disk. Twilio submission means provider acceptance.

## Native application and overview

A single main-actor watcher serves the Overview, Rules, Activity, Settings, and menu bar. Window closure leaves the watcher running. Quit cancels the worker and sign-in task without clearing the saved monitoring preference. Check Inbox Now runs one pass while paused after setup is ready.

Fresh settings start paused with no rules or delivery channels enabled. The Overview guides users to connect Gmail, test the selected AI, and assign an enabled rule to an authorized channel. Creating a new configuration requires a successful connection test before starting. Existing saved configurations retain their previous setup and monitoring preferences. The public starter rules remain available as examples.

Scan state stores unique message IDs listed, excerpts fetched, classifications completed, and emails with a verified match for the last attempt. The last successful inbox check advances independently of notification submission. Values are absent before the first recorded attempt and remain account-scoped across relaunch.

## Rule persistence and evidence

Rules store a stable UUID, name, natural-language condition, enabled flag, and selected channels. Legacy string rules retain their text and are assigned deterministic IDs, numbered names, and both previously available channels. Global settings continue to gate actual delivery. The next settings write stores the structured rules. Existing processed emails and pending sends remain in the scan state. Partial classifications persist unresolved rule IDs and already queued channel IDs. Retries evaluate only unresolved rules and queue only newly eligible channels. The checkpoint stays eligible for retry until the affected email is resolved.

The JSON response has a single `matches` array. Each match has a `rule_id`, one to three `evidence` objects with a `field` and exact `quote`, and a required nullable `deadline`. An empty array means no match. Malformed structures and duplicate, unknown, or disabled IDs fail the whole response. Evidence and deadline checks are scoped to each known rule. A rejected match remains unresolved while independently verified matches can queue delivery. The app builds its explanation from exact quotes and displays the deadline as copied text only. Deadline validation requires an explicit cue and a recognizable time expression in the email. Its temporal anchor must appear in cited subject or body evidence. A verbatim date fragment or equivalent ISO spelling of an explicit UTC minute can resolve to the full source phrase. Conflicting dates, added zones, alternatives, and caveated deadlines remain unresolved. These checks verify what the input says. Semantic relevance, exclusions, and the reliability of the email sender still depend on the model and source text.

The Rules test sheet exercises the same provider and validator with a synthetic sender, subject, and body. Its result stays in the sheet and has no scan or delivery path.

## Credential and data boundaries

- The runtime file picker accepts the Google Desktop OAuth JSON shape and bounds the import size. The app uses fixed Google OAuth endpoints. Browser sign-in uses loopback, PKCE, and state validation. The Gmail scope is read-only. [Google desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app)
- The existing macOS Keychain item holds the Google desktop client, refresh token, connected account address, OpenAI key, and Twilio credentials. Access tokens remain in memory. Non-sensitive preferences, including the polling interval, save immediately to `~/Library/Application Support/PingMe/settings.json`. Credential edits are saved separately to Keychain. macOS ServiceManagement owns actual launch-at-login registration, and PingMe records the selected preference after successful registration or removal. SwiftUI receives credential presence and account status rather than restoring saved secrets into editable fields.
- The app reads legacy OAuth settings and the existing Keychain item. It writes the client to Keychain, reads back and verifies the expected record, and atomically replaces settings with the preference-only encoding. A mismatch or failed verification preserves the legacy file. A retry after an interrupted settings write reuses the verified Keychain record. Explicit legacy SMS consent is preserved. Existing explicit OpenAI consent is preserved. A previously saved key alone does not enable cloud inference.
- Original OAuth downloads, old app bundles built with embedded credentials, legacy CLI state, and backups are outside the native migration. Disconnect removes the local account token. Remote access revocation remains available through the Google Account.
- Provider HTTP sessions reject redirects and enforce resource timeouts.
- Ollama uses a URLSession restricted by the adapter to loopback endpoints, with direct transport and redirects blocked. Discovery filters known cloud model names and remote metadata. Before sending email text, PingMe checks model details for remote aliases. Use a trusted Ollama daemon with cloud features disabled. A local proxy or a modified daemon can still forward prompts independently. [Ollama discovery](https://docs.ollama.com/api/tags) and [Ollama cloud settings](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features)
- With consent, OpenAI receives enabled rule IDs and conditions, sender and subject, and up to 12,000 characters of email body text. Attachment bodies are excluded, responses request `store: false`, and the configured OpenAI key is used only in the authorization header. Treat user rules and email excerpts as potentially sensitive data. The classifier result cannot choose recipients, alter credentials, or invoke actions. It can still classify a misleading email incorrectly.
- Twilio receives the configured numbers and a generic message. Subjects and rule names remain in local Activity. Privacy settings control subject and rule-name previews in macOS notifications. Activity stores verified excerpts and deadlines only after opt-in, and disabling retention removes those details from readable local scan files. Cleanup attempts all inbox files, reports errors, and retries on launch while retention is off. Legacy rows show only delivery information that was recorded. New delivery states distinguish queued, retry pending, submitted, and skipped. Submitted represents the provider accepting the request.

## Build and tests

Run `./mac/build.sh` on macOS with a Swift 5.9-or-newer Apple toolchain. SwiftPM builds the native executable for the Mac running the build. The script packages it with Info.plist, public starter rules, and an explicit list of [branding assets](../branding/README.md), signs ad hoc by default, and verifies the signature before installing the output at `dist/PingMe.app`. It restores the previous bundle if promotion fails. Public downloads still need a separate Developer ID, hardened runtime, notarization, and stapling workflow. [Apple notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

With Swift 6 or newer, run `xcrun swift test --build-system native --disable-xctest` for the core and adapter suites. The macOS workflow runs tests and builds with a synthetic root OAuth file present, then verifies the signature and resource allowlist. Tests exercise synthetic email matching, partial delivery failure, restart deduplication, and Keychain migration behavior through fake storage functions. Mocked HTTP tests cover local model discovery, structured output and JSON mode, malformed and out-of-range responses, transport failures, missing models, cloud consent, and switching without fallback. The synthetic rule dataset also supports an opt-in local Ollama evaluation. Native notification permissions, login items, and actual Keychain behavior need a controlled macOS smoke test.

## Files that stay local

- OAuth downloads, refresh and access tokens, API keys, local environment files, Keychain exports, signing private keys, and notarization credentials.
- PingMe Application Support copies, personal rules, real email fixtures, logs, crash dumps, screenshots with private data, and local databases or sidecars.
- Compiled bundles and packaging outputs, SwiftPM and Xcode caches, Finder metadata, and legacy CLI caches.

The [.gitignore](../.gitignore) covers common paths and filename patterns. The public `rules.json` contains starter examples. Use synthetic data in tests and review staged files for credential formats before publication. Ignore rules cannot remove material already added to Git history.
