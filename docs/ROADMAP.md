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

## Phase 5 — End-to-end testing and security review

The source and local Git history review found no non-placeholder credential matches. Provider sessions reject redirects and apply resource timeouts. Monitoring records accepted deliveries before honoring cancellation and pauses classification when the active delivery backlog reaches its safety limit. Evidence cleanup attempts each inbox independently and retries on launch when retention is off. The offline suite passes 47 tests, including four regressions from this review.

## Before public preview

- Run the manual workflow on macOS 14 on Apple Silicon. Cover first launch, Keychain prompts, Gmail consent and reconnect, local Ollama, rule editing and testing, notification permissions and previews, login items, menu bar controls, and install and upgrade paths.
- Confirm Activity retention and account data removal expectations. A provider that accepts a message without returning a response leaves delivery uncertain and a later retry may duplicate it.
- Expand Gmail MIME and OAuth callback fixtures. Review the legacy CLI support path and public starter examples.
- The repository includes the MIT license. Check hosted CI on the exact release commit. Apply Developer ID signing, hardened runtime, notarization, and stapling before distributing downloadable builds.
