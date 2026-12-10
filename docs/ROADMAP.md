# PingMe roadmap

## Phase 1 — Secure native foundation

Implemented the native SwiftUI app and core package, isolated provider integrations, verified the OAuth migration with fake storage, and added a credential-free bundle build and offline macOS CI workflow.

## Phase 2 — AI provider choice

Implemented Ollama as the default for new settings and configurable OpenAI as an explicit cloud choice. Existing configurations keep their provider and saved cloud consent. Settings provide local model discovery, a synthetic Ollama connection test, an OpenAI model access check, and status for configuration and provider failures. Monitoring switches providers after saving settings and backs off after classification failures. It preserves the existing per-account scan checkpoint and notification queue.

Ollama stays on loopback and rejects models identified as remote. The local test suite covers model discovery, validation, cloud consent, retry, and the absence of automatic fallback. Validate behavior against a running local Ollama server with a synthetic inbox before preview distribution.

## Before public preview

- Verify macOS 14 and the supported CPU architectures, notification permission states, login item behavior, and install and upgrade paths. Exercise real Keychain behavior with synthetic credentials in an isolated account.
- Offer generic native notification previews, clearer Activity retention, and account data removal. Consider local SMS rate limits and ambiguous submission handling.
- Expand Gmail MIME and OAuth callback fixtures. Review the legacy CLI support path and public starter examples.
- Decide on the open-source license, run hosted CI and secret scanning, and add Developer ID signing, hardened runtime, notarization, and stapling for downloadable builds.
