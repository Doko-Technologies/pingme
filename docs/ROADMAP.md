# PingMe roadmap

## Phase 1 — Secure native foundation

Implemented the native SwiftUI app and core package, isolated provider integrations, verified the OAuth migration with fake storage, and added a credential-free bundle build and offline macOS CI workflow.

## Phase 2 — AI provider choice

Implemented Ollama as the default for new settings and configurable OpenAI as an explicit cloud choice. Existing configurations keep their provider and saved cloud consent. Settings provide local model discovery, a synthetic Ollama connection test, an OpenAI model access check, and status for configuration and provider failures. Monitoring switches providers after saving settings and backs off after classification failures. It preserves the existing per-account scan checkpoint and notification queue.

Ollama stays on loopback and rejects models identified as remote. The local test suite covers model discovery, validation, cloud consent, retry, and the absence of automatic fallback. Validate behavior against a running local Ollama server with a synthetic inbox before preview distribution.

## Phase 3 — Dynamic rules and classification reliability

Implemented named rules with stable IDs, enable controls and per-rule channels, a shared evidence-validated classification contract, a synthetic rule test sheet, and channel-level deduplication. Offline tests cover the rule dataset, invalid outputs, settings migration, retries, and restart behavior. The optional Ollama runner measures classification quality with the same synthetic dataset.

## Phase 4 — Native macOS experience

Implemented a macOS sidebar with Overview, Rules, Activity, and Settings, plus menu bar commands backed by the same watcher. The Overview shows real scan counters and setup progress. Activity supports search and delivery filtering, and stores verified evidence and deadlines only after opt-in. New configurations start paused and require a connection test and a usable notification rule before starting.

## Phase 4.2 — Application branding

Implemented The Ping from the approved SVG master. The sidebar uses the full-color mark, the menu bar uses template artwork for both monitoring states, and the bundle declares a multi-resolution macOS icon. The branding directory documents usage and contains a reproducible generator for standalone Command Line Tools. Verify the menu bar, Finder, Dock, and About panel visually before preview distribution.

## Before public preview

- Verify macOS 14 and the supported CPU architectures, notification permission states, login item behavior, and install and upgrade paths. Exercise real Keychain behavior with synthetic credentials in an isolated account.
- Confirm native privacy controls and consider clearer Activity retention and account data removal. Consider local SMS rate limits and ambiguous submission handling.
- Expand Gmail MIME and OAuth callback fixtures. Review the legacy CLI support path and public starter examples.
- Decide on the open-source license, run hosted CI and secret scanning, and add Developer ID signing, hardened runtime, notarization, and stapling for downloadable builds.
