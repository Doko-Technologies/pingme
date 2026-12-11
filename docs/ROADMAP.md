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

## Phase 6 — v0.1.0 open-source release preparation

The native Swift app is the supported implementation. The standalone Python prototype is retired from the current tree. The README, community templates, and security and privacy documentation are ready for maintainer review. The [draft release notes](RELEASE-v0.1.0.md) describe the source-only release. The development Mac verified live Gmail classification and notification presentation after launching the installed app from Applications.

Before publishing, confirm the MIT attribution and artwork provenance, enable and check GitHub private vulnerability reporting, replace screenshot placeholders with sanitized captures when available, and check hosted CI on the exact release commit.

Follow-up compatibility checks include macOS 14 runtime, Intel hardware, and optional paid provider workflows. Developer ID signing and notarization can be revisited if the project plans downloadable builds.
